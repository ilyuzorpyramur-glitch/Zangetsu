import 'package:dio/dio.dart';
import 'package:intl/intl.dart';

import '../anilist/anilist_graphql.dart';
import '../metadata/tmdb.dart';
import 'catalogue_card.dart';

/// The release calendar, built on the phone instead of on our catalogue
/// server: AniList's public airing schedule for anime episodes, TMDB Discover
/// for film and series premieres.
///
/// Times are printed in Moscow time, exactly like the server did — the
/// calendar is a Russian screen and a device in another zone must not shift
/// what "airing tonight" means.
class LocalCalendarService {
  LocalCalendarService({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  static const String _shikiApi = 'https://shikimori.io/api';
  static const String _ua = 'Hataru/1.0';
  static final DateFormat _date = DateFormat('yyyy-MM-dd');
  static final DateFormat _time = DateFormat('HH:mm');
  static const Duration _msk = Duration(hours: 3);

  static const String _airingQuery = r'''
query ($start: Int, $end: Int, $page: Int) {
  Page(page: $page, perPage: 50) {
    pageInfo { hasNextPage }
    airingSchedules(airingAt_greater: $start, airingAt_lesser: $end, sort: TIME) {
      episode
      airingAt
      media {
        id
        idMal
        isAdult
        title { romaji english }
        coverImage { large }
        bannerImage
        averageScore
        format
      }
    }
  }
}''';

  /// A month (`YYYY-MM`) of releases, grouped by Moscow date.
  Future<CatalogueCalendar> month(String monthKey) async {
    final parts = monthKey.split('-');
    final year = int.tryParse(parts.first) ?? DateTime.now().year;
    final month = parts.length > 1
        ? (int.tryParse(parts[1]) ?? DateTime.now().month)
        : DateTime.now().month;
    final first = DateTime(year, month, 1);
    final next = DateTime(year, month + 1, 1);

    final results = await Future.wait([
      _anime(first, next).catchError((_) => const <CalendarEvent>[]),
      _premieres(first, next, tv: false)
          .catchError((_) => const <CalendarEvent>[]),
      _premieres(first, next, tv: true)
          .catchError((_) => const <CalendarEvent>[]),
    ]);

    final byDate = <String, List<CalendarEvent>>{};
    final counts = <String, int>{};
    for (final ev in results.expand((r) => r)) {
      (byDate[ev.date] ??= []).add(ev);
      counts[ev.kind] = (counts[ev.kind] ?? 0) + 1;
    }
    for (final list in byDate.values) {
      list.sort((a, b) => (a.time ?? '99:99').compareTo(b.time ?? '99:99'));
    }
    return CatalogueCalendar(
      month: '${first.year.toString().padLeft(4, '0')}-'
          '${first.month.toString().padLeft(2, '0')}',
      byDate: byDate,
      counts: counts,
    );
  }

  Future<List<CalendarEvent>> _anime(DateTime first, DateTime next) async {
    // Moscow midnight as a UTC instant: the window AniList gets must match
    // the days the grid shows.
    final startSec = DateTime.utc(first.year, first.month, first.day)
            .subtract(_msk)
            .millisecondsSinceEpoch ~/
        1000;
    final endSec = DateTime.utc(next.year, next.month, next.day)
            .subtract(_msk)
            .millisecondsSinceEpoch ~/
        1000;

    final raw = <Map<String, dynamic>>[];
    var page = 1;
    while (page <= 5) {
      final data = await _anilist(startSec, endSec, page);
      final pageMap = data?['Page'];
      final list = (pageMap is Map) ? pageMap['airingSchedules'] : null;
      if (list is! List || list.isEmpty) break;
      raw.addAll(list.whereType<Map>().map((m) => Map<String, dynamic>.from(m)));
      final hasNext = pageMap is Map &&
          pageMap['pageInfo'] is Map &&
          pageMap['pageInfo']['hasNextPage'] == true;
      if (!hasNext) break;
      page += 1;
    }

    final malIds = <int>{};
    for (final r in raw) {
      final media = r['media'];
      if (media is! Map || media['isAdult'] == true) continue;
      final mal = media['idMal'];
      if (mal is int) malIds.add(mal);
    }
    final ruNames = await _shikimoriTitles(malIds);

    final out = <CalendarEvent>[];
    for (final r in raw) {
      final media = r['media'];
      if (media is! Map || media['isAdult'] == true) continue;
      final airingAt = r['airingAt'];
      if (airingAt is! int) continue;
      final msk = DateTime.fromMillisecondsSinceEpoch(
        airingAt * 1000,
        isUtc: true,
      ).add(_msk);
      if (msk.isBefore(first) || !msk.isBefore(next)) continue;
      final titleMap = media['title'];
      final romaji = titleMap is Map ? (titleMap['romaji'] as String?) : null;
      final english = titleMap is Map ? (titleMap['english'] as String?) : null;
      final mal = media['idMal'] is int ? media['idMal'] as int : null;
      final ru = mal == null ? null : ruNames[mal];
      final title = (ru != null && ru.isNotEmpty)
          ? ru
          : (romaji?.isNotEmpty == true ? romaji! : (english ?? ''));
      if (title.isEmpty) continue;
      final cover = (media['coverImage'] is Map)
          ? media['coverImage']['large'] as String?
          : null;
      final episode = (r['episode'] as num?)?.toInt() ?? 0;
      out.add(
        CalendarEvent(
          date: _date.format(msk),
          kind: 'anime',
          title: title,
          label: episode > 0 ? 'Серия $episode' : 'Эпизод',
          time: _time.format(msk),
          cover: cover,
          anilistId: (media['id'] as num?)?.toInt(),
          idMal: mal,
          score: (media['averageScore'] as num?)?.toDouble(),
          episode: episode,
          formatCode: (media['format'] as String?) ?? '',
          source: 'airing',
        ),
      );
    }
    return out;
  }

  Future<Map<String, dynamic>?> _anilist(
    int startSec,
    int endSec,
    int page,
  ) async {
    try {
      final res = await _dio.post<dynamic>(
        AniListGraphql.endpoint,
        data: {
          'query': _airingQuery,
          'variables': {'start': startSec, 'end': endSec, 'page': page},
        },
        options: Options(
          headers: AniListGraphql.headers,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      final data = res.data;
      if (data is Map && data['data'] is Map) {
        return Map<String, dynamic>.from(data['data'] as Map);
      }
    } catch (_) {}
    return null;
  }

  /// Russian names for the anime in the month: one Shikimori call per 50 ids.
  Future<Map<int, String>> _shikimoriTitles(Set<int> ids) async {
    final out = <int, String>{};
    final list = ids.toList();
    for (var i = 0; i < list.length; i += 50) {
      final chunk = list.sublist(i, i + 50 > list.length ? list.length : i + 50);
      try {
        final res = await _dio.get<dynamic>(
          '$_shikiApi/animes',
          queryParameters: {'ids': chunk.join(','), 'limit': 50},
          options: Options(
            headers: {'User-Agent': _ua, 'Accept': 'application/json'},
            validateStatus: (s) => s != null && s < 500,
          ),
        );
        final data = res.data;
        if (data is! List) continue;
        for (final raw in data) {
          if (raw is! Map) continue;
          final id = raw['id'];
          final mal = id is int ? id : int.tryParse('$id');
          final ru = (raw['russian'] as String?)?.trim();
          if (mal != null && ru != null && ru.isNotEmpty) out[mal] = ru;
        }
      } catch (_) {
        // A missing Russian name is not a reason to lose the date.
      }
    }
    return out;
  }

  Future<List<CalendarEvent>> _premieres(
    DateTime first,
    DateTime next, {
    required bool tv,
  }) async {
    final field = tv ? 'first_air_date' : 'primary_release_date';
    final out = <CalendarEvent>[];
    for (var page = 1; page <= 2; page++) {
      final data = await _tmdbGet('/discover/${tv ? 'tv' : 'movie'}', {
        'language': 'ru-RU',
        'sort_by': 'popularity.desc',
        '$field.gte': _date.format(first),
        '$field.lte': _date.format(next.subtract(const Duration(days: 1))),
        'page': page,
      });
      final rows = (data?['results'] as List?) ?? const [];
      for (final raw in rows) {
        if (raw is! Map) continue;
        final j = Map<String, dynamic>.from(raw);
        final id = (j['id'] as num?)?.toInt();
        final dateStr = (j[field] as String?) ?? '';
        if (id == null || dateStr.isEmpty) continue;
        final parsed = DateTime.tryParse(dateStr);
        if (parsed == null || parsed.isBefore(first) || !parsed.isBefore(next)) {
          continue;
        }
        final ru = tv
            ? ((j['name'] as String?) ?? '').trim()
            : ((j['title'] as String?) ?? '').trim();
        final original = tv
            ? ((j['original_name'] as String?) ?? '').trim()
            : ((j['original_title'] as String?) ?? '').trim();
        final title = ru.isNotEmpty ? ru : original;
        if (title.isEmpty) continue;
        final poster = (j['poster_path'] as String?) ?? '';
        final vote = (j['vote_average'] as num?)?.toDouble();
        out.add(
          CalendarEvent(
            date: _date.format(parsed),
            kind: tv ? 'tv' : 'movie',
            title: title,
            label: 'Премьера',
            cover: poster.isEmpty ? null : '${Tmdb.img}/w342$poster',
            tmdbId: id,
            score: vote == null || vote <= 0 ? null : vote * 10,
            formatCode: tv ? 'TV' : 'MOVIE',
            source: 'premiere',
          ),
        );
      }
    }
    return out;
  }

  Future<Map<String, dynamic>?> _tmdbGet(
    String path,
    Map<String, dynamic> query,
  ) async {
    for (final host in [Tmdb.base, 'https://${Tmdb.fallbackHost}/3']) {
      try {
        final res = await _dio.get<dynamic>(
          '$host$path',
          queryParameters: {...query, 'api_key': Tmdb.apiKey},
          options: Options(receiveTimeout: const Duration(seconds: 15)),
        );
        final data = res.data;
        if (data is Map) return Map<String, dynamic>.from(data);
      } catch (_) {}
    }
    return null;
  }
}
