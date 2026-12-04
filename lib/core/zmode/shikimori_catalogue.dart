import 'package:dio/dio.dart';

import '../models/episode.dart';
import '../models/home_section.dart';
import '../models/media_detail.dart';
import '../models/media_item.dart';
import '../models/media_extras.dart';
import '../models/provider_info.dart';
import 'anime_catalogue.dart';
import 'metadata_filters.dart';
import 'zmode_ids.dart';

/// Anime metadata from Shikimori — the app's only catalogue.
///
/// Shikimori is the Russian anime database: every title carries an official
/// Russian name and a Russian synopsis, the genres/studios have Russian
/// labels, the roles endpoint gives characters together with their voice
/// actors, and the score is the one Russian viewers actually use. Ids are MAL
/// ids, which is also what every source uses for matching, so a title opened
/// from here finds its episodes in the built-in sites without a lookup.
///
/// Rates: Shikimori allows 5 rps / 90 rpm unauthenticated; the app asks for a
/// row per screen, so nothing here needs throttling beyond not looping.
class ShikimoriCatalogue implements AnimeCatalogue {
  ShikimoriCatalogue(this._dio);

  final Dio _dio;

  // Shikimori moved off .one: that host answers every call with a 301 and the
  // API client does not chase redirects, which is why the rows came back empty.
  static const String _api = 'https://shikimori.io/api';
  static const String _img = 'https://shikimori.io';
  static const String _ua = 'Hataru/1.0';

  /// Kinds browsed on Home. Manga/novel reading is not wired to Shikimori yet.
  static const String _animeKinds = 'tv,movie,ova,ona,special';

  static const int _rowLimit = 40;

  Future<Response<dynamic>> _get(String path, [Map<String, dynamic>? q]) =>
      _dio.get<dynamic>(
        '$_api$path',
        queryParameters: q,
        options: Options(
          headers: {'User-Agent': _ua, 'Accept': 'application/json'},
          // Shikimori answers 404 for an unknown id; let callers say so.
          validateStatus: (s) => s != null && s < 500,
        ),
      );

  static List<Map<String, dynamic>> _list(dynamic data) => [
    for (final e in (data is List ? data : const []))
      if (e is Map) Map<String, dynamic>.from(e),
  ];

  static String? _abs(String? path) {
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('http')) return path;
    return '$_img$path';
  }

  static String _titleOf(Map<String, dynamic> j) {
    final ru = (j['russian'] as String?)?.trim();
    if (ru != null && ru.isNotEmpty) return ru;
    return ((j['name'] as String?) ?? '').trim();
  }

  static String? _romajiOf(Map<String, dynamic> j) {
    final n = (j['name'] as String?)?.trim();
    if (n == null || n.isEmpty) return null;
    return n == _titleOf(j) ? null : n;
  }

  static String? _posterOf(Map<String, dynamic> j) {
    final image = j['image'];
    if (image is! Map) return null;
    return _abs(
      (image['original'] ?? image['preview'] ?? image['x96']) as String?,
    );
  }

  static int? _scoreOf(Map<String, dynamic> j) {
    final raw = j['score'];
    final v = raw is num ? raw.toDouble() : double.tryParse('$raw');
    if (v == null || v <= 0) return null;
    return (v * 10).round(); // Shikimori reports 0-10, the app 0-100
  }

  static MediaStatus _statusOf(String? s) => switch (s) {
    'ongoing' => MediaStatus.ongoing,
    'released' => MediaStatus.completed,
    'anons' => MediaStatus.unknown,
    _ => MediaStatus.unknown,
  };

  static MediaItem _item(Map<String, dynamic> j) {
    final id = j['id'];
    final malId = id is int ? id : int.tryParse('$id');
    return MediaItem(
      id: malId == null ? '${j['url']}' : 'mal:$malId',
      title: _titleOf(j),
      englishTitle: _romajiOf(j),
      cover: _posterOf(j),
      coverHeaders: const {'Referer': '$_img/'},
      banner: _posterOf(j),
      url: ZmodeIds.showUrl(ZCanonical(ZKind.anime, 'mal:$malId')),
      type: ProviderType.anime,
      sourceId: ZmodeIds.sourceId,
      malId: malId,
      score: _scoreOf(j),
      status: j['status'] == null ? null : _statusOf(j['status'] as String?),
    );
  }

  /// Season token for [DateTime.now()], e.g. `fall_2026`.
  static String _currentSeason() {
    final n = DateTime.now();
    final season = switch (n.month) {
      1 || 2 || 3 => 'winter',
      4 || 5 || 6 => 'spring',
      7 || 8 || 9 => 'summer',
      _ => 'fall',
    };
    return '${season}_${n.year}';
  }

  /// Home row definitions: (title, query fragment, row id).
  static const List<(String, String, String)> _rows = [
    ('Новинки', 'season=_SEASON_&order=popularity', 'season'),
    ('Топ по рейтингу', 'order=ranked', 'ranked'),
    ('Популярное', 'order=popularity', 'popularity'),
  ];

  static String _queryFor(String fragment, int page) {
    final f = fragment.replaceFirst('_SEASON_', _currentSeason());
    return 'limit=$_rowLimit&page=$page&kind=$_animeKinds&censored=true&$f';
  }

  String _rowUrl(String fragment, int page) =>
      '$_api/animes?${_queryFor(fragment, page)}';

  @override
  Future<List<HomeSection>> home(ZKind kind) async {
    if (kind != ZKind.anime) return const [];
    final results = await Future.wait([
      for (final row in _rows)
        _dio
            .get<dynamic>(
              _rowUrl(row.$2, 1),
              options: Options(
                headers: {'User-Agent': _ua, 'Accept': 'application/json'},
                validateStatus: (s) => s != null && s < 500,
              ),
            )
            .then((r) => _list(r.data))
            .catchError((_) => const <Map<String, dynamic>>[]),
    ]);
    final out = <HomeSection>[];
    for (var i = 0; i < _rows.length; i++) {
      if (results[i].isEmpty) continue;
      out.add(
        HomeSection(
          title: _rows[i].$1,
          items: [for (final j in results[i]) _item(j)],
          more: BrowseMore(
            sourceId: ZmodeIds.sourceId,
            kind: 'meta_row',
            categoryId: _rows[i].$3,
          ),
        ),
      );
    }
    return out;
  }

  @override
  Future<List<MediaItem>> browseRow(ZKind kind, String rowId, int page) async {
    if (kind != ZKind.anime) return const [];
    final row = _rows.where((r) => r.$3 == rowId).firstOrNull;
    if (row == null) return const [];
    final r = await _get('/animes', {
      'limit': _rowLimit,
      'page': page,
      'kind': _animeKinds,
      'censored': 'true',
      ..._parseFragment(row.$2),
    });
    return [for (final j in _list(r.data)) _item(j)];
  }

  /// Turns a row fragment (`season=X&order=Y`) into query parameters.
  static Map<String, String> _parseFragment(String fragment) {
    final out = <String, String>{};
    for (final part in fragment.split('&')) {
      final i = part.indexOf('=');
      if (i <= 0) continue;
      out[part.substring(0, i)] = part
          .substring(i + 1)
          .replaceFirst('_SEASON_', _currentSeason());
    }
    return out;
  }

  @override
  Future<List<MediaItem>> search(String q, ZKind kind) async {
    final query = q.trim();
    if (query.isEmpty || kind != ZKind.anime) return const [];
    final r = await _get('/animes', {
      'search': query,
      'limit': 50,
      'order': 'popularity',
      'kind': _animeKinds,
      'censored': 'true',
    });
    return [for (final j in _list(r.data)) _item(j)];
  }

  /// Shikimori is not wired to the filter sheet yet — plain search only, so the
  /// UI hides the filters instead of showing results that only look filtered.
  @override
  bool get supportsFilters => false;

  @override
  Future<List<MediaItem>> searchFiltered(
    String q,
    ZKind kind, {
    MetaFilters? filters,
    int page = 1,
  }) async {
    if (kind != ZKind.anime) return const [];
    final query = q.trim();
    if (query.isEmpty) {
      // A browse with no text: fall back to the popular page so the grid is
      // never blank when a screen opens it without a query.
      return browseRow(kind, 'popularity', page);
    }
    final r = await _get('/animes', {
      'search': query,
      'limit': 50,
      'page': page,
      'order': 'popularity',
      'kind': _animeKinds,
      'censored': 'true',
    });
    return [for (final j in _list(r.data)) _item(j)];
  }

  static int? _idOf(ZCanonical c) {
    final raw = c.id;
    final n = raw.startsWith('mal:') ? raw.substring(4) : raw;
    return int.tryParse(n);
  }

  static String _stripBb(String html) {
    var s = html;
    if (s.contains('[')) {
      s = s.replaceAll(RegExp(r'\[/?[a-zA-Z][^\]]*\]'), '');
    }
    if (s.contains('<')) {
      s = s
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n')
          .replaceAll(RegExp(r'<[^>]+>'), '');
    }
    return s
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  static List<String> _genreNames(Map<String, dynamic> j) => [
    for (final g in (j['genres'] is List ? j['genres'] as List : const []))
      if (g is Map)
        ((g['russian'] as String?) ?? (g['name'] as String?) ?? '').trim(),
  ].where((e) => e.isNotEmpty).toList();

  static List<String> _studioNames(Map<String, dynamic> j) => [
    for (final s in (j['studios'] is List ? j['studios'] as List : const []))
      if (s is Map) ((s['name'] as String?) ?? '').trim(),
  ].where((e) => e.isNotEmpty).toList();

  static int _episodeCount(Map<String, dynamic> j) {
    final total = (j['episodes'] as num?)?.toInt() ?? 0;
    final aired = (j['episodes_aired'] as num?)?.toInt() ?? 0;
    if (total > 0) return total;
    return aired;
  }

  static List<Episode> _episodes(Map<String, dynamic> j) {
    final id = (j['id'] as num).toInt();
    final count = _episodeCount(j);
    final aired = (j['episodes_aired'] as num?)?.toInt() ?? count;
    return [
      for (var n = 1; n <= count; n++)
        Episode(
          id: '$id:$n',
          title: 'Серия $n',
          number: n.toDouble(),
          url: ZmodeIds.episodeUrl(ZCanonical(ZKind.anime, 'mal:$id'), n),
          date: null,
          unavailable: n > aired ? 'не вышла' : null,
        ),
    ];
  }

  /// Characters with their voice actors. Shikimori returns the Russian names
  /// for both when it has them.
  Future<List<CastMember>> _cast(String id) async {
    try {
      final r = await _get('/animes/$id/roles');
      final rows = _list(r.data);
      final out = <CastMember>[];
      // Main cast first, then the rest — the tab shows a curated few above the
      // fold and a long list below.
      rows.sort((a, b) {
        final am = (a['roles'] as List?)?.contains('Main') == true ? 0 : 1;
        final bm = (b['roles'] as List?)?.contains('Main') == true ? 0 : 1;
        return am.compareTo(bm);
      });
      for (final row in rows) {
        final ch = row['character'];
        if (ch is! Map) continue;
        final name =
            ((ch['russian'] as String?) ?? (ch['name'] as String?) ?? '').trim();
        if (name.isEmpty) continue;
        final img = ch['image'];
        String? photo;
        if (img is Map) {
          photo = _abs((img['original'] ?? img['preview']) as String?);
        }
        final person = row['person'];
        String? va;
        if (person is Map) {
          va =
              ((person['russian'] as String?) ??
                      (person['name'] as String?) ??
                      '')
                  .trim();
          if (va.isEmpty) va = null;
        }
        out.add(
          CastMember(
            name: name,
            role: va,
            photo: photo,
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<MediaDetail> detail(ZCanonical c) async {
    final id = _idOf(c);
    if (id == null) {
      throw StateError('Shikimori: not a MAL id: ${c.id}');
    }
    final r = await _get('/animes/$id');
    if (r.statusCode != 200 || r.data is! Map) {
      throw StateError('Shikimori: title $id not found (${r.statusCode})');
    }
    final j = Map<String, dynamic>.from(r.data as Map);
    final cast = await _cast('$id');
    final item = _item(j);
    final airedOn = j['aired_on'] as String?;
    final duration = (j['duration'] as num?)?.toInt();
    return MediaDetail(
      id: 'mal:$id',
      title: item.title,
      englishTitle: item.englishTitle,
      cover: item.cover,
      coverHeaders: const {'Referer': '$_img/'},
      banner: item.cover,
      url: ZmodeIds.showUrl(c),
      description: _stripBb((j['description'] as String?) ?? ''),
      status: _statusOf(j['status'] as String?),
      genres: _genreNames(j),
      studios: _studioNames(j),
      episodes: _episodes(j),
      cast: [for (final m in cast) m.name],
      year: airedOn != null && airedOn.length >= 4
          ? airedOn.substring(0, 4)
          : null,
      type: ProviderType.anime,
      sourceId: ZmodeIds.sourceId,
      malId: id,
      castMembers: cast,
      score: _scoreOf(j),
      format: switch (j['kind']) {
        'tv' => 'ТВ',
        'movie' => 'Фильм',
        'ova' => 'OVA',
        'ona' => 'ONA',
        'special' => 'Спешл',
        _ => null,
      },
      durationMins: duration,
      startDate: airedOn != null ? DateTime.tryParse(airedOn) : null,
      endDate: (j['released_on'] as String?) is String
          ? DateTime.tryParse(j['released_on'] as String)
          : null,
    );
  }

  @override
  Future<List<Episode>> episodes(ZCanonical c) async {
    final id = _idOf(c);
    if (id == null) return const [];
    final r = await _get('/animes/$id');
    if (r.data is! Map) return const [];
    return _episodes(Map<String, dynamic>.from(r.data as Map));
  }
}
