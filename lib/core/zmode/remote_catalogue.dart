import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../models/credit_person.dart';
import '../models/episode.dart';
import '../models/home_section.dart';
import '../models/media_detail.dart';
import '../models/media_extras.dart';
import '../models/media_item.dart';
import '../models/person.dart';
import 'book_audio.dart';
import '../models/provider_info.dart';
import 'catalogue_card.dart';
import 'news_item.dart';
import 'zmode_ids.dart';
import '../di/injector.dart';
import '../playback/playback_prefs.dart';
import '../profiles/viewer_profile.dart';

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

  /// The 18+ half of the catalogue is asked for only when the owner turned
  /// the adult-catalogue switch on in Settings → Privacy (and the active
  /// profile is not a kids one). The same switch already governs the AniList
  /// half, so there is one age gate in the app, not two.
  bool get _nsfw {
    if (!sl.isRegistered<PlaybackPrefs>() ||
        !sl<PlaybackPrefs>().adultMetadata) {
      return false;
    }
    return !sl.isRegistered<ViewerProfileStore>() ||
        sl<ViewerProfileStore>().adultMetadataAllowed;
  }

  String get sourceId => ZmodeIds.sourceId;

  /// The wire name of the catalogue half to browse.
  ///
  /// «Фильмы/ТВ» is one tab over two TMDb halves, so it asks for `movie_tv`
  /// and the server answers with films and series together; the card's own
  /// `media_type` decides which half a title belongs to.
  static String _kindName(ZKind kind) => switch (kind) {
    ZKind.manga => 'manga',
    ZKind.hentai => 'hentai',
    ZKind.novel => 'novel',
    ZKind.book => 'book',
    ZKind.movie => 'movie_tv',
    ZKind.dorama => 'dorama',
    ZKind.tv => 'tv',
    _ => 'anime',
  };

  static ProviderType _providerType(ZKind kind) => switch (kind) {
    ZKind.manga || ZKind.hentai => ProviderType.manga,
    ZKind.novel || ZKind.book => ProviderType.novel,
    ZKind.movie || ZKind.tv || ZKind.dorama => ProviderType.movie,
    _ => ProviderType.anime,
  };

  /// Which half of the catalogue a card belongs to: the server stamps every
  /// row with `media_type`, and on the mixed tab that is the only answer —
  /// the browse kind there is `movie_tv`.
  static ZKind _itemKind(Map<String, dynamic> j, ZKind browse) =>
      switch (j['media_type']) {
        'movie' => ZKind.movie,
        'tv' => ZKind.tv,
        'dorama' => ZKind.dorama,
        'manga' => ZKind.manga,
        'hentai' => ZKind.hentai,
        'book' => ZKind.book,
        'anime' => ZKind.anime,
        _ => browse,
      };

  /// A film or series is addressed by its TMDb id; the anime half keeps its
  /// AniList id. Which one a row carries is what `media_type` says.
  static ({String id, ZKind kind}) _identity(
    Map<String, dynamic> j,
    ZKind browse,
  ) {
    final kind = _itemKind(j, browse);
    // Books are addressed by our own catalogue row id: their showcase is
    // Flibusta's, and that book has no AniList/TMDb id to key on.
    if (kind == ZKind.book || kind == ZKind.hentai || kind == ZKind.dorama) {
      // A gallery/book/drama is one row of our own catalogue and has no
      // AniList or TMDb id, so the row id is its identity.
      final rowId = (j['id'] as num?)?.toInt() ?? 0;
      return (id: '$rowId', kind: kind);
    }
    final tmdbId = (j['tmdb_id'] as num?)?.toInt();
    if ((kind == ZKind.movie || kind == ZKind.tv) &&
        tmdbId != null &&
        tmdbId > 0) {
      return (id: 'tmdb:$tmdbId', kind: kind);
    }
    final anilistId = (j['anilist_id'] as num?)?.toInt() ?? 0;
    return (id: 'al:$anilistId', kind: kind);
  }

  MediaItem item(Map<String, dynamic> j, {ZKind kind = ZKind.anime}) {
    final ident = _identity(j, kind);
    final anilistId = (j['anilist_id'] as num?)?.toInt() ?? 0;
    final tmdbId = (j['tmdb_id'] as num?)?.toInt();
    final screen = ident.kind == ZKind.movie || ident.kind == ZKind.tv;
    return MediaItem(
      id: ident.id,
      title: (j['title'] ?? '') as String,
      englishTitle: j['title_original'] as String?,
      cover: j['cover'] as String?,
      banner: j['banner'] as String?,
      url: ZmodeIds.showUrl(ZCanonical(ident.kind, ident.id)),
      type: _providerType(ident.kind),
      sourceId: ZmodeIds.sourceId,
      genres: (j['genres'] as List?)?.cast<String>() ?? const [],
      status: _status(j['status_code'] as String?),
      score: j['score'] == null ? null : ((j['score'] as num) * 10).round(),
      anilistId: anilistId > 0 ? anilistId : null,
      tmdbId: screen ? tmdbId : null,
      tmdbIsTv: ident.kind == ZKind.tv,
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
        queryParameters: {'kind': _kindName(kind), if (_nsfw) 'nsfw': 1},
      );
      final rows = (r.data?['rows'] as List?) ?? const [];
      return [
        for (final row in rows.cast<Map<String, dynamic>>())
          HomeSection(
            title: (row['title'] ?? '') as String,
            items: [
              for (final it
                  in (row['items'] as List? ?? const [])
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
    String? row,
    int page = 1,
    int perPage = 30,
    ZKind kind = ZKind.anime,
  }) async {
    try {
      final r = await _dio.get<Map<String, dynamic>>(
        '/api/v1/catalog',
        queryParameters: {
          if (search != null && search.trim().isNotEmpty)
            'search': search.trim(),
          if (genre != null) 'genre': genre,
          if (formatCode != null) 'format': formatCode,
          if (statusCode != null) 'status': statusCode,
          if (seasonCode != null) 'season': seasonCode,
          if (year != null) 'year': year,
          if (minScore != null) 'min_score': minScore,
          'kind': _kindName(kind),
          if (_nsfw) 'nsfw': 1,
          if (row != null && row.isNotEmpty) 'row': row,
          'sort': sort,
          'page': page,
          'per_page': perPage,
        },
      );
      final items = [
        for (final it
            in (r.data?['items'] as List? ?? const [])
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
      queryParameters: {'kind': _kindName(kind), if (_nsfw) 'nsfw': 1},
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

  /// A shuffled page of titles for the card feed. [seed] keeps the same
  /// page stable between calls, so a swipe does not reshuffle what is already
  /// in hand.
  Future<List<CatalogueCard>> cards({int limit = 20, int? seed}) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/cards',
      queryParameters: {'limit': limit, if (seed != null) 'seed': seed},
    );
    return [
      for (final j
          in ((r.data?['items'] as List?) ?? const [])
              .cast<Map<String, dynamic>>())
        CatalogueCard.fromJson(this, j),
    ];
  }

  /// Anime news for the «Новости» tab: ANN articles, translated on the VPS.
  ///
  /// [kind] is the tab the reader is in (`anime`, `manga`, `novel`, `dorama`,
  /// `game`) — the server keeps manga news out of the Anime tab. Newest first:
  /// the feed stays in publication order and the top of the screen uses the
  /// same list as its "main" carousel.
  Future<List<NewsItem>> news({
    int limit = 40,
    int offset = 0,
    String kind = 'all',
  }) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/news',
      queryParameters: {
        'limit': limit,
        'kind': kind,
        if (offset > 0) 'offset': offset,
      },
      options: Options(receiveTimeout: const Duration(seconds: 30)),
    );
    return [
      for (final j
          in ((r.data?['items'] as List?) ?? const [])
              .cast<Map<String, dynamic>>())
        NewsItem.fromJson(j),
    ].where((n) => n.title.isNotEmpty).toList();
  }

  /// One story in full: its paragraphs and pictures in the author's order.
  Future<NewsItem> newsDetail(int id) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/news/$id',
      options: Options(receiveTimeout: const Duration(seconds: 20)),
    );
    return NewsItem.fromJson(r.data ?? const {});
  }

  /// A month (`YYYY-MM`) of releases from every tab, ready for the calendar.
  Future<CatalogueCalendar> calendar(String month) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/calendar',
      queryParameters: {'month': month},
      options: Options(receiveTimeout: const Duration(seconds: 45)),
    );
    return CatalogueCalendar.fromJson(r.data ?? const {});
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
  /// The «Книги/Аудиокниги» tab's two halves as raw rows.
  ///
  /// Books and audiobooks do not need a [ZKind]: a book card opens the reader
  /// by its own row id, and an audiobook card opens the player with the track
  /// list the server already resolved. Both halves are shelves of plain maps
  /// (`id`, `title`, `cover`, `authors`, `narrators`, `audio_seconds`…), so the
  /// screen reads them directly instead of forcing them through the video
  /// `MediaItem` shape.
  Future<List<({String id, String title, List<Map<String, dynamic>> items})>>
  bookHome({String kind = 'book'}) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/home',
      queryParameters: {'kind': kind},
    );
    return [
      for (final row
          in ((r.data?['rows'] as List?) ?? const [])
              .cast<Map<String, dynamic>>())
        (
          id: (row['id'] ?? '') as String,
          title: (row['title'] ?? '') as String,
          items: ((row['items'] as List?) ?? const [])
              .cast<Map<String, dynamic>>(),
        ),
    ];
  }

  Future<({List<Map<String, dynamic>> items, int total})> bookCatalog({
    String kind = 'book',
    String? search,
    String? genre,
    String sort = 'popular',
    int page = 1,
    int perPage = 30,
  }) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/catalog',
      queryParameters: {
        'kind': kind,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (genre != null && genre.isNotEmpty) 'genre': genre,
        'sort': sort,
        'page': page,
        'per_page': perPage,
      },
    );
    return (
      items: ((r.data?['items'] as List?) ?? const [])
          .cast<Map<String, dynamic>>(),
      total: ((r.data?['total'] as num?) ?? 0).toInt(),
    );
  }

  Future<Map<String, dynamic>> bookFilters({String kind = 'book'}) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/filters',
      queryParameters: {'kind': kind},
    );
    return r.data ?? const {};
  }

  /// The track list of one audiobook. The server re-reads the site's page when
  /// its signed mp3 urls have expired, so this is also the "play" call.
  Future<List<Map<String, dynamic>>> audiobookTracks(
    int id, {
    bool refresh = false,
  }) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/audiobook/tracks',
      queryParameters: {'title_id': id, if (refresh) 'refresh': 1},
      options: Options(receiveTimeout: const Duration(seconds: 30)),
    );
    return ((r.data?['tracks'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
  }

  /// One catalogue row by our own id — how a book card is addressed.
  Future<Map<String, dynamic>?> titleById(int id) async {
    final r = await _dio.get<Map<String, dynamic>>('/api/v1/titles/$id');
    return r.data;
  }

  Future<Map<String, dynamic>?> title(int anilistId) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/titles/by-anilist/$anilistId',
    );
    return r.data;
  }

  /// A film or a series by its TMDb id — the identity the «Фильмы/ТВ» tab
  /// uses, because that catalogue came from TMDB.
  Future<Map<String, dynamic>?> titleByTmdb(int tmdbId, {ZKind? kind}) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/titles/by-tmdb/$tmdbId',
      queryParameters: kind == null
          ? null
          : {'kind': kind == ZKind.tv ? 'tv' : 'movie'},
    );
    return r.data;
  }

  /// An actor of a film or series: one server-built page (TMDB's filmography
  /// and social links, Wikidata's awards, height and education). The phone
  /// never calls TMDB/Wikidata itself — this catalogue owns the keys and the
  /// cache.
  Future<Map<String, dynamic>?> person(int tmdbId) async {
    try {
      final r = await _dio.get<Map<String, dynamic>>('/api/v1/people/$tmdbId');
      return r.data;
    } catch (_) {
      return null;
    }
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
    final ident = _identity(j, kind);
    // «Слушать»: the server names the audiobook of the same work (or the card
    // IS one). Parked in BookAudio — the detail screen reads it by row id.
    final audio = j['audio'];
    if (audio is Map) {
      BookAudio.put(
        ident.id,
        titleId: (audio['title_id'] as num?)?.toInt() ?? 0,
        narrators: [
          for (final n in (audio['narrators'] as List? ?? const []))
            if (n is String && n.isNotEmpty) n,
        ],
        seconds: (audio['seconds'] as num?)?.toInt(),
      );
    } else if (j['media_type'] == 'audiobook' && ident.id.isNotEmpty) {
      final rowId = int.tryParse(ident.id);
      if (rowId != null) {
        BookAudio.put(
          ident.id,
          titleId: rowId,
          narrators: [
            for (final n in (j['narrators'] as List? ?? const []))
              if (n is String && n.isNotEmpty) n,
          ],
          seconds: (j['audio_seconds'] as num?)?.toInt(),
        );
      }
    }
    final chars = (j['characters'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    return MediaDetail(
      id: ident.id,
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
      type: _providerType(ident.kind),
      sourceId: ZmodeIds.sourceId,
      score: j['score'] == null ? null : ((j['score'] as num) * 10).round(),
      format: (j['format_code'] ?? j['format']) as String?,
      durationMins: (j['duration_min'] as num?)?.toInt(),
      startDate: DateTime.tryParse((j['start_date'] as String?) ?? ''),
      endDate: DateTime.tryParse((j['end_date'] as String?) ?? ''),
      authors: (j['authors'] as List?)?.cast<String>() ?? const [],
      authorPeople: [
        for (final a
            in (j['authors_full'] as List? ?? const [])
                .cast<Map<String, dynamic>>())
          CreditPerson.fromJson(a),
      ],
      studioCredits: [
        for (final st
            in (j['studios_full'] as List? ?? const [])
                .cast<Map<String, dynamic>>())
          StudioCredit.fromJson(st),
      ],
      airedLabel: j['aired_label'] as String?,
      nextEpisodeLabel: j['next_episode_label'] as String?,
      trailerUrl: j['trailer_url'] as String?,
      malId: (j['id_mal'] as num?)?.toInt(),
      airingAt: DateTime.tryParse((j['next_airing_at'] as String?) ?? ''),
      nextEpisode: (j['next_episode'] as num?)?.toInt(),
      // A film/series card carries its actors in `cast` (TMDB credits, billing
      // order); anime and manga keep their characters in `characters`.
      castMembers: [
        for (final c
            in ((j['cast'] as List?) ?? const []).cast<Map<String, dynamic>>())
          CastMember(
            name: ((c['name'] ?? '') as String),
            role: c['character'] as String?,
            photo: c['image'] as String?,
            person: (c['tmdb_person_id'] as num?) == null
                ? null
                : PersonRef(
                    id: (c['tmdb_person_id'] as num).toInt(),
                    source: PersonSource.tmdb,
                    name: ((c['name'] ?? '') as String),
                    photo: c['image'] as String?,
                  ),
          ),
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
        for (final r
            in (j['relations'] as List? ?? const [])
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
