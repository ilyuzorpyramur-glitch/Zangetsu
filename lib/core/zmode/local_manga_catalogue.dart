import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../models/home_section.dart';
import '../models/media_detail.dart';
import '../models/media_item.dart';
import '../models/provider_info.dart';
import 'zmode_ids.dart';

/// Reading shelves built on the phone from MangaDex.
///
/// «Комиксы», «Хентай манга» and «Порно комиксы» used to be rows in our own
/// server database. With the server gone they read MangaDex's public API
/// directly: it is the same source the reading screen already pulls chapters
/// from, so a card, its chapters and their pages now come from one place and
/// cannot disagree about what a title is.
class LocalMangaCatalogue {
  LocalMangaCatalogue(this._dio);

  final Dio _dio;

  static const String _api = 'https://api.mangadex.org';
  static const int _pageSize = 24;

  static const List<({String id, String title, String query, bool latest})>
  _comicsRows = [
    (id: 'c:popular', title: 'Популярные комиксы', query: '', latest: false),
    (id: 'c:new', title: 'Новые комиксы', query: '', latest: true),
  ];

  static const List<({String id, String title, String query, bool latest})>
  _hentaiRows = [
    (id: 'h:popular', title: 'Популярное', query: '', latest: false),
    (id: 'h:new', title: 'Новинки', query: '', latest: true),
  ];

  static const List<({String id, String title, String query, bool latest})>
  _pornComicsRows = [
    (id: 'pc:popular', title: 'Популярные', query: '', latest: false),
    (id: 'pc:new', title: 'Новинки', query: '', latest: true),
  ];

  bool _nsfw(ZKind kind) => kind == ZKind.hentai || kind == ZKind.pornComics;

  List<({String id, String title, String query, bool latest})> _rowsFor(
    ZKind kind,
  ) => switch (kind) {
    ZKind.hentai => _hentaiRows,
    ZKind.pornComics => _pornComicsRows,
    _ => _comicsRows,
  };

  List<String> _ratings(ZKind kind) => switch (kind) {
    ZKind.hentai => const ['erotica', 'pornographic'],
    ZKind.pornComics => const ['pornographic'],
    _ => const ['safe', 'suggestive'],
  };

  Future<List<HomeSection>> home(ZKind kind) async {
    final rows = _rowsFor(kind);
    final loaded = await Future.wait([
      for (final r in rows)
        _list(kind, query: r.query, page: 1, latest: r.latest).catchError((
          Object e,
        ) {
          debugPrint('[manga-local] row ${r.id} failed: $e');
          return const <MediaItem>[];
        }),
    ]);
    return [
      for (var i = 0; i < rows.length; i++)
        if (loaded[i].isNotEmpty)
          HomeSection(
            title: rows[i].title,
            items: loaded[i],
            more: BrowseMore(
              sourceId: ZmodeIds.sourceId,
              kind: 'zm_manga_local',
              categoryId: rows[i].id,
            ),
          ),
    ];
  }

  Future<List<MediaItem>> browseRow(ZKind kind, String rowId, int page) async {
    final row = _rowsFor(kind).where((r) => r.id == rowId).firstOrNull;
    if (row == null) return const [];
    return _list(kind, query: row.query, page: page, latest: row.latest);
  }

  Future<List<MediaItem>> search(String query, ZKind kind) async {
    if (query.trim().isEmpty) {
      return _list(kind, query: '', page: 1, latest: false);
    }
    return _list(kind, query: query, page: 1, latest: false, relevance: true);
  }

  Future<MediaDetail> detail(ZCanonical c, {Dio? chaptersDio}) async {
    final uuid = c.id.startsWith('md:') ? c.id.substring(3) : c.id;
    if (!_isUuid(uuid)) throw ArgumentError('manga-local: bad id ${c.id}');
    final res = await _dio.get<dynamic>(
      '$_api/manga/$uuid',
      queryParameters: {
        'includes[]': ['cover_art', 'author', 'artist'],
      },
      options: _options(),
    );
    final data = res.data is Map
        ? Map<String, dynamic>.from(res.data as Map)
        : null;
    final j = data?['data'];
    if (j is! Map) throw StateError('manga-local: HTTP ${res.statusCode}');
    return _detailFrom(Map<String, dynamic>.from(j), c.kind);
  }

  // ── MangaDex ─────────────────────────────────────────────────────────────

  static bool _isUuid(String s) => RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  ).hasMatch(s);

  Options _options() => Options(
    headers: const {'Accept': 'application/json'},
    receiveTimeout: const Duration(seconds: 25),
    validateStatus: (s) => s != null && s < 500,
  );

  Future<List<MediaItem>> _list(
    ZKind kind, {
    required String query,
    required int page,
    required bool latest,
    bool relevance = false,
  }) async {
    final params = <String, dynamic>{
      'limit': _pageSize,
      'offset': (page - 1) * _pageSize,
      'contentRating[]': _ratings(kind),
      'includes[]': ['cover_art'],
      'hasAvailableChapters': true,
      // Russian chapters first — the reader picks ru before en — but an
      // English-only gallery is better than an empty shelf.
      'availableTranslatedLanguage[]': ['ru', 'en'],
      if (query.trim().isNotEmpty) 'title': query.trim(),
    };
    if (latest) {
      params['order[latestUploadedChapter]'] = 'desc';
    } else if (relevance && query.trim().isNotEmpty) {
      params['order[relevance]'] = 'desc';
    } else {
      params['order[followedCount]'] = 'desc';
    }
    final res = await _dio.get<dynamic>(
      '$_api/manga',
      queryParameters: params,
      options: _options(),
    );
    final data = res.data is Map
        ? Map<String, dynamic>.from(res.data as Map)
        : null;
    final rows = data?['data'];
    if (rows is! List) return const [];
    return [
      for (final raw in rows)
        if (raw is Map)
          if (_itemFrom(Map<String, dynamic>.from(raw), kind) case final item?)
            item,
    ];
  }

  MediaItem? _itemFrom(Map<String, dynamic> j, ZKind kind) {
    final id = '${j['id'] ?? ''}'.trim();
    if (id.isEmpty) return null;
    final a = (j['attributes'] is Map)
        ? Map<String, dynamic>.from(j['attributes'] as Map)
        : const <String, dynamic>{};
    final title = _titleOf(a);
    if (title.isEmpty) return null;
    final canonical = ZCanonical(kind, 'md:$id');
    return MediaItem(
      id: canonical.id,
      title: title,
      englishTitle: _altTitleOf(a),
      cover: _coverOf(j),
      url: ZmodeIds.showUrl(canonical),
      type: ProviderType.manga,
      sourceId: ZmodeIds.sourceId,
      genres: _tagsOf(a).take(3).toList(),
      score: null,
      isAdult: _nsfw(kind),
    );
  }

  MediaDetail _detailFrom(Map<String, dynamic> j, ZKind kind) {
    final id = '${j['id'] ?? ''}'.trim();
    final a = (j['attributes'] is Map)
        ? Map<String, dynamic>.from(j['attributes'] as Map)
        : const <String, dynamic>{};
    final canonical = ZCanonical(kind, 'md:$id');
    final descMap = a['description'];
    String? description;
    if (descMap is Map) {
      description = '${descMap['ru'] ?? descMap['en'] ?? ''}'.trim();
      if (description.isEmpty) description = null;
    }
    final year = (a['year'] as num?)?.toInt();
    return MediaDetail(
      id: canonical.id,
      title: _titleOf(a),
      englishTitle: _altTitleOf(a),
      cover: _coverOf(j),
      url: ZmodeIds.showUrl(canonical),
      description: description,
      genres: _tagsOf(a),
      // Chapters are filled from the MangaDex provider by the repository;
      // this is the metadata half of the page.
      episodes: const [],
      type: ProviderType.manga,
      sourceId: 'mangadex',
      year: year == null ? null : '$year',
      status: switch ('${a['status'] ?? ''}') {
        'ongoing' => MediaStatus.ongoing,
        'completed' => MediaStatus.completed,
        'hiatus' => MediaStatus.hiatus,
        'cancelled' => MediaStatus.cancelled,
        _ => MediaStatus.unknown,
      },
      format: 'Манга',
      isAdult: _nsfw(kind),
    );
  }

  static String _titleOf(Map<String, dynamic> a) {
    final t = a['title'];
    if (t is Map) {
      for (final key in const ['ru', 'en', 'ja-ro', 'ja']) {
        final v = '${t[key] ?? ''}'.trim();
        if (v.isNotEmpty) return v;
      }
      for (final v in t.values) {
        final s = '$v'.trim();
        if (s.isNotEmpty) return s;
      }
    }
    return '';
  }

  static String? _altTitleOf(Map<String, dynamic> a) {
    final alt = a['altTitles'];
    if (alt is List) {
      for (final m in alt) {
        if (m is Map) {
          final en = '${m['en'] ?? m['ru'] ?? ''}'.trim();
          if (en.isNotEmpty) return en;
        }
      }
    }
    return null;
  }

  static String? _coverOf(Map<String, dynamic> j) {
    final rel = j['relationships'];
    if (rel is! List) return null;
    for (final r in rel) {
      if (r is! Map || r['type'] != 'cover_art') continue;
      final attrs = r['attributes'];
      if (attrs is Map) {
        final file = '${attrs['fileName'] ?? ''}'.trim();
        if (file.isNotEmpty) {
          return 'https://uploads.mangadex.org/covers/${j['id']}/$file.512.jpg';
        }
      }
    }
    return null;
  }

  static List<String> _tagsOf(Map<String, dynamic> a) {
    final tags = a['tags'];
    if (tags is! List) return const [];
    final out = <String>[];
    for (final t in tags) {
      if (t is! Map) continue;
      final attrs = t['attributes'];
      if (attrs is! Map) continue;
      final name = attrs['name'];
      if (name is Map) {
        final en = '${name['ru'] ?? name['en'] ?? ''}'.trim();
        if (en.isNotEmpty) out.add(en);
      }
    }
    return out;
  }
}
