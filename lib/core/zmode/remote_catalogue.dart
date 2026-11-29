import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../models/episode.dart';
import '../models/home_section.dart';
import '../models/media_detail.dart';
import '../models/media_extras.dart';
import '../models/media_item.dart';
import '../models/person.dart';
import '../models/provider_info.dart';
import 'zmode_ids.dart';

/// Client for our own catalogue (Postgres + FastAPI on the owner's VPS).
///
/// The server owns the showcase: titles, Russian names and descriptions,
/// characters, and — since matching runs there — the list of sources each
/// title plays from. The app only renders what this returns and never builds
/// the catalogue from source sites itself.
class RemoteCatalogue {
  RemoteCatalogue({String? baseUrl, Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl ?? defaultBaseUrl,
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
              headers: {'Accept': 'application/json'},
            ),
          );

  /// Public HTTPS endpoint (hostkey VPS, Caddy + Let's Encrypt on a sslip.io
  /// hostname — no domain needed yet).
  static const String defaultBaseUrl = 'https://82-22-53-78.sslip.io';

  final Dio _dio;

  String get sourceId => ZmodeIds.sourceId;

  static String _showUrl(int anilistId, ZKind kind) =>
      ZmodeIds.showUrl(ZCanonical(kind, 'al:$anilistId'));

  /// The wire name of a catalogue half. Only anime and manga are served by
  /// this API; movie/TV mode keeps reading the anime rows it always did.
  static String _kindName(ZKind kind) => switch (kind) {
    ZKind.manga => 'manga',
    ZKind.novel => 'novel',
    _ => 'anime',
  };

  static ProviderType _providerType(ZKind kind) => switch (kind) {
    ZKind.manga => ProviderType.manga,
    ZKind.novel => ProviderType.novel,
    _ => ProviderType.anime,
  };

  MediaItem item(Map<String, dynamic> j, {ZKind kind = ZKind.anime}) {
    final anilistId = (j['anilist_id'] as num).toInt();
    return MediaItem(
      id: 'al:$anilistId',
      title: (j['title'] ?? '') as String,
      englishTitle: j['title_original'] as String?,
      cover: j['cover'] as String?,
      banner: j['banner'] as String?,
      url: _showUrl(anilistId, kind),
      type: _providerType(kind),
      sourceId: ZmodeIds.sourceId,
      genres: (j['genres'] as List?)?.cast<String>() ?? const [],
      status: _status(j['status_code'] as String?),
      score: j['score'] == null ? null : ((j['score'] as num) * 10).round(),
      anilistId: anilistId,
    );
  }

  static MediaStatus _status(String? code) => switch (code) {
    'RELEASING' => MediaStatus.ongoing,
    'FINISHED' => MediaStatus.completed,
    'HIATUS' => MediaStatus.hiatus,
    'CANCELLED' => MediaStatus.cancelled,
    _ => MediaStatus.unknown,
  };

  Future<List<HomeSection>> home({ZKind kind = ZKind.anime}) async {
    try {
      final r = await _dio.get<Map<String, dynamic>>(
        '/api/v1/home',
        queryParameters: {'kind': _kindName(kind)},
      );
      final rows = (r.data?['rows'] as List?) ?? const [];
      return [
        for (final row in rows.cast<Map<String, dynamic>>())
          HomeSection(
            title: (row['title'] ?? '') as String,
            items: [
              for (final it in (row['items'] as List? ?? const [])
                  .cast<Map<String, dynamic>>())
                item(it, kind: kind),
            ],
            // The row id tells the repository how to page this row in
            // "See all" — the server rows are real slices of the catalogue,
            // not a fixed 30-item sample.
            more: BrowseMore(
              sourceId: sourceId,
              kind: (row['id'] ?? '') as String,
            ),
          ),
      ];
    } catch (e) {
      debugPrint('[catalogue] home failed: $e');
      rethrow;
    }
  }

  Future<({List<MediaItem> items, int total})> catalog({
    String? search,
    String? genre,
    String? formatCode,
    String? statusCode,
    String? seasonCode,
    int? year,
    int? minScore,
    String sort = 'popular',
    int page = 1,
    int perPage = 30,
    ZKind kind = ZKind.anime,
  }) async {
    try {
      final r = await _dio.get<Map<String, dynamic>>(
        '/api/v1/catalog',
        queryParameters: {
          if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
          if (genre != null) 'genre': genre,
          if (formatCode != null) 'format': formatCode,
          if (statusCode != null) 'status': statusCode,
          if (seasonCode != null) 'season': seasonCode,
          if (year != null) 'year': year,
          if (minScore != null) 'min_score': minScore,
          'kind': _kindName(kind),
          'sort': sort,
          'page': page,
          'per_page': perPage,
        },
      );
      final items = [
        for (final it in (r.data?['items'] as List? ?? const [])
            .cast<Map<String, dynamic>>())
          item(it, kind: kind),
      ];
      return (items: items, total: ((r.data?['total'] as num?) ?? 0).toInt());
    } catch (e) {
      debugPrint('[catalogue] catalog failed: $e');
      rethrow;
    }
  }

  /// Everything a title list can be narrowed by (formats, statuses, years,
  /// genres with counts) — the filter sheet reads its options from here, so a
  /// format added to the catalogue appears without an app update.
  Future<Map<String, dynamic>> filters({ZKind kind = ZKind.anime}) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/filters',
      queryParameters: {'kind': _kindName(kind)},
    );
    return r.data ?? const {};
  }

  /// A character: Russian bio, and every title they appear in.
  ///
  /// [fromTitle] is the AniList id of the title the card was opened from; the
  /// server uses it to keep generic pooled characters ("Narrator") from
  /// claiming works of another franchise.
  Future<Map<String, dynamic>?> character(
    int anilistId, {
    int? fromTitle,
  }) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/characters/$anilistId',
      queryParameters: {'from_title': ?fromTitle},
    );
    return r.data;
  }

  /// A voice actor: photo, bio, the characters they voiced, and their works.
  Future<Map<String, dynamic>?> staff(int anilistId) async {
    final r = await _dio.get<Map<String, dynamic>>('/api/v1/staff/$anilistId');
    return r.data;
  }

  /// Next [days] days of airing episodes.
  Future<List<Map<String, dynamic>>> schedule({int days = 7}) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/schedule',
      queryParameters: {'days': days},
    );
    return ((r.data?['items'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
  }

  /// Full title with characters and the server-side source matches.
  Future<Map<String, dynamic>?> title(int anilistId) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/titles/by-anilist/$anilistId',
    );
    return r.data;
  }

  /// Same title, addressed by its MAL id (the schedule's fallback identity).
  Future<Map<String, dynamic>?> titleByMal(int malId, {ZKind? kind}) async {
    // MAL numbers anime and manga separately: a manga relation opening its
    // prequel must say so, or the catalogue answers with the anime that shares
    // the number (or with nothing).
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/titles/by-mal/$malId',
      // The catalogue knows two modes: a novel lives under manga there.
      queryParameters: kind == null
          ? null
          : {'kind': kind == ZKind.anime ? 'anime' : 'manga'},
    );
    return r.data;
  }

  MediaDetail detail(
    Map<String, dynamic> j, {
    required String url,
    List<Episode> episodes = const [],
    ZKind kind = ZKind.anime,
  }) {
    final anilistId = (j['anilist_id'] as num).toInt();
    final chars = (j['characters'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    return MediaDetail(
      id: 'al:$anilistId',
      title: (j['title'] ?? '') as String,
      englishTitle: j['title_original'] as String?,
      nativeTitle: j['title_native'] as String?,
      cover: j['cover'] as String?,
      banner: j['banner'] as String?,
      url: url,
      description: j['description'] as String?,
      status: _status(j['status_code'] as String?),
      genres: (j['genres'] as List?)?.cast<String>() ?? const [],
      studios: (j['studios'] as List?)?.cast<String>() ?? const [],
      episodes: episodes,
      year: j['year']?.toString(),
      type: _providerType(kind),
      sourceId: ZmodeIds.sourceId,
      score: j['score'] == null ? null : ((j['score'] as num) * 10).round(),
      format: (j['format_code'] ?? j['format']) as String?,
      durationMins: (j['duration_min'] as num?)?.toInt(),
      startDate: DateTime.tryParse((j['start_date'] as String?) ?? ''),
      endDate: DateTime.tryParse((j['end_date'] as String?) ?? ''),
      authors: (j['authors'] as List?)?.cast<String>() ?? const [],
      airedLabel: j['aired_label'] as String?,
      nextEpisodeLabel: j['next_episode_label'] as String?,
      trailerUrl: j['trailer_url'] as String?,
      malId: (j['id_mal'] as num?)?.toInt(),
      airingAt: DateTime.tryParse((j['next_airing_at'] as String?) ?? ''),
      nextEpisode: (j['next_episode'] as num?)?.toInt(),
      castMembers: [
        for (final c in chars)
          CastMember(
            name: (c['name'] ?? '') as String,
            role: _roleRu(c['role'] as String?),
            photo: c['image'] as String?,
            person: (c['anilist_id'] as num?) == null
                ? null
                : PersonRef(
                    id: (c['anilist_id'] as num).toInt(),
                    source: PersonSource.anilistCharacter,
                    name: (c['name'] ?? '') as String,
                    photo: c['image'] as String?,
                    fromTitle: (j['anilist_id'] as num?)?.toInt(),
                  ),
          ),
      ],
      cast: [for (final c in chars) (c['name'] ?? '') as String],
      relations: [
        for (final r in (j['relations'] as List? ?? const [])
            .cast<Map<String, dynamic>>())
          MediaRelation(
            title: (r['title'] ?? '') as String,
            cover: r['cover'] as String?,
            relation: r['relation'] as String?,
            malId: (r['mal_id'] as num?)?.toInt(),
            anilistId: (r['anilist_id'] as num?)?.toInt(),
            // The catalogue tags every relation with its own kind: a manga
            // card's "Адаптация" is the anime, and the anime card's is the
            // manga. Without this the row opened a manga as if it were a film.
            isReading: (r['kind'] as String?) == 'manga',
          ),
      ],
      synonyms: const [],
    );
  }

  static String? _roleRu(String? role) => switch (role) {
    'MAIN' => 'Главный',
    'SUPPORTING' => 'Второстепенный',
    'BACKGROUND' => 'Фоновый',
    _ => role,
  };
}
