import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../models/episode.dart';
import '../models/home_section.dart';
import '../models/media_detail.dart';
import '../models/media_item.dart';
import '../models/provider_info.dart';
import 'zmode_ids.dart';

/// The 18+ video catalogue, built on the phone.
///
/// These rows used to arrive from our catalogue server, with the stream URL
/// signed by it. The server is gone, so «Порно» and «Хентай» now read Eporner's
/// own public API directly: the same site the app already opens in its embed
/// WebView when a clip is played, so the catalogue and the player speak about
/// the same video ids.
///
/// Playback deliberately stays in that WebView. Eporner signs its mp4 to the
/// browser session, and a bare link handed to mpv comes back 403 — the embed
/// page is the only reliable player, which is what [DetailScreen] does with an
/// `eporner://` episode.
class AdultCatalogue {
  AdultCatalogue(this._dio);

  final Dio _dio;

  static const String _api = 'https://www.eporner.com/api/v2';
  static const String _ua =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36';

  static const int _pageSize = 30;

  /// A row and the query that fills it. `rowId` is what the "See all" grid
  /// sends back, so it must stay stable across builds.
  static const List<({String id, String title, String query, String order})>
  _pornRows = [
    (id: 'p:top', title: 'Популярное сейчас', query: '', order: 'top-weekly'),
    (id: 'p:new', title: 'Новинки', query: '', order: 'latest'),
    (id: 'p:month', title: 'Топ месяца', query: '', order: 'top-monthly'),
  ];

  static const List<({String id, String title, String query, String order})>
  _hentaiRows = [
    (id: 'h:top', title: 'Хентай', query: 'hentai', order: 'top-weekly'),
    (id: 'h:new', title: 'Хентай · новинки', query: 'hentai', order: 'latest'),
    (
      id: 'h:anime',
      title: 'Аниме-хентай',
      query: 'anime hentai',
      order: 'top-monthly',
    ),
  ];

  List<({String id, String title, String query, String order})> _rowsFor(
    ZKind kind,
  ) => kind == ZKind.hentaiVideo ? _hentaiRows : _pornRows;

  Future<List<HomeSection>> home(ZKind kind) async {
    final rows = _rowsFor(kind);
    final loaded = await Future.wait([
      for (final r in rows)
        _search(kind, r.query, order: r.order, page: 1).catchError((Object e) {
          debugPrint('[adult] row ${r.id} failed: $e');
          return const <MediaItem>[];
        }),
    ]);
    return [
      for (var i = 0; i < rows.length; i++)
        if (loaded[i].isNotEmpty)
          HomeSection(
            title: rows[i].title,
            items: loaded[i],
            // The grid asks for page 2..N through `browseMore`; the row id
            // carries both the query and the ordering.
            more: BrowseMore(
              sourceId: ZmodeIds.sourceId,
              kind: 'zm_adult',
              categoryId: rows[i].id,
            ),
          ),
    ];
  }

  Future<List<MediaItem>> browseRow(ZKind kind, String rowId, int page) async {
    final row = _rowsFor(kind).where((r) => r.id == rowId).firstOrNull;
    if (row == null) return const [];
    return _search(kind, row.query, order: row.order, page: page);
  }

  Future<List<MediaItem>> search(String query, ZKind kind) =>
      _search(kind, query, order: 'top-weekly', page: 1);

  Future<MediaDetail> detail(ZCanonical c) async {
    final id = _videoIdOf(c.id);
    if (id == null) throw ArgumentError('adult: bad id ${c.id}');
    final j = await _get('/video/id/', {'id': id});
    return _detailFrom(j, c.kind);
  }

  // ── Eporner ──────────────────────────────────────────────────────────────

  static String? _videoIdOf(String id) {
    final s = id.startsWith('ep:') ? id.substring(3) : id;
    if (s.isEmpty || s.contains('/') || s.contains(':')) return null;
    return s;
  }

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, dynamic> query,
  ) async {
    final res = await _dio.get<dynamic>(
      '$_api$path',
      queryParameters: {...query, 'thumbsize': 'big', 'per_page': _pageSize},
      options: Options(
        headers: {'Accept': 'application/json', 'User-Agent': _ua},
        receiveTimeout: const Duration(seconds: 20),
        validateStatus: (s) => s != null && s < 500,
      ),
    );
    final data = res.data;
    if (data is! Map) throw StateError('adult: HTTP ${res.statusCode}');
    return Map<String, dynamic>.from(data);
  }

  Future<List<MediaItem>> _search(
    ZKind kind,
    String query, {
    required String order,
    required int page,
  }) async {
    final j = await _get('/video/search/', {
      'query': query,
      'order': order,
      'page': page,
    });
    final videos = j['videos'];
    if (videos is! List) return const [];
    final out = <MediaItem>[];
    for (final raw in videos) {
      if (raw is! Map) continue;
      final item = _itemFrom(Map<String, dynamic>.from(raw), kind);
      if (item != null) out.add(item);
    }
    return out;
  }

  MediaItem? _itemFrom(Map<String, dynamic> j, ZKind kind) {
    final id = '${j['id'] ?? ''}'.trim();
    if (id.isEmpty) return null;
    final title = _cleanText('${j['title'] ?? ''}');
    if (title.isEmpty) return null;
    final cover = _thumb(j);
    final keywords = _keywords(j['keywords']);
    final seconds = (j['length_sec'] as num?)?.toInt() ?? 0;
    final rate = double.tryParse('${j['rate'] ?? ''}');
    final canonical = ZCanonical(kind, 'ep:$id');
    return MediaItem(
      id: canonical.id,
      title: title,
      cover: cover,
      url: ZmodeIds.showUrl(canonical),
      type: ProviderType.movie,
      sourceId: ZmodeIds.sourceId,
      genres: keywords.take(3).toList(),
      score: rate == null ? null : (rate * 20).round(),
      isAdult: true,
    );
  }

  MediaDetail _detailFrom(Map<String, dynamic> j, ZKind kind) {
    final id = '${j['id'] ?? ''}'.trim();
    final title = _cleanText('${j['title'] ?? ''}');
    final canonical = ZCanonical(kind, 'ep:$id');
    final keywords = _keywords(j['keywords']);
    final seconds = (j['length_sec'] as num?)?.toInt() ?? 0;
    final rate = double.tryParse('${j['rate'] ?? ''}');
    return MediaDetail(
      id: canonical.id,
      title: title.isEmpty ? 'Видео' : title,
      cover: _thumb(j),
      banner: _thumb(j),
      url: ZmodeIds.showUrl(canonical),
      description: keywords.isEmpty
          ? null
          : 'Теги: ${keywords.take(12).join(', ')}',
      genres: keywords.take(6).toList(),
      episodes: [
        Episode(
          id: id,
          title: seconds > 0
              ? 'Видео · ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}'
              : 'Видео',
          number: 1,
          url: 'eporner://video/$id',
          // The detail screen opens the embed player for this scheme.
        ),
      ],
      type: ProviderType.movie,
      sourceId: ZmodeIds.sourceId,
      score: rate == null ? null : (rate * 20).round(),
      durationMins: seconds > 0 ? (seconds / 60).ceil() : null,
      format: 'Видео',
      isAdult: true,
    );
  }

  static String? _thumb(Map<String, dynamic> j) {
    final def = j['default_thumb'];
    if (def is Map) {
      final src = '${def['src'] ?? ''}'.trim();
      if (src.isNotEmpty) return src;
    }
    final thumbs = j['thumbs'];
    if (thumbs is List) {
      for (final t in thumbs) {
        if (t is Map) {
          final src = '${t['src'] ?? ''}'.trim();
          if (src.isNotEmpty) return src;
        }
      }
    }
    return null;
  }

  static List<String> _keywords(Object? raw) {
    final s = '${raw ?? ''}'.trim();
    if (s.isEmpty) return const [];
    final seen = <String>{};
    final out = <String>[];
    for (final part in s.split(',')) {
      final tag = part.trim();
      if (tag.isEmpty) continue;
      final key = tag.toLowerCase();
      if (!seen.add(key)) continue;
      out.add(tag);
    }
    return out;
  }

  /// Eporner returns titles with HTML entities and stray whitespace.
  static String _cleanText(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
