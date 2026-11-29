import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../models/episode.dart';
import '../models/home_section.dart';
import '../models/media_detail.dart';
import '../models/media_extras.dart';
import '../models/media_item.dart';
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
  static const String defaultBaseUrl = 'https://77-105-146-108.sslip.io';

  final Dio _dio;

  String get sourceId => ZmodeIds.sourceId;

  static String _showUrl(int anilistId) =>
      ZmodeIds.showUrl(ZCanonical(ZKind.anime, 'al:$anilistId'));

  MediaItem item(Map<String, dynamic> j) {
    final anilistId = (j['anilist_id'] as num).toInt();
    return MediaItem(
      id: 'al:$anilistId',
      title: (j['title'] ?? '') as String,
      englishTitle: j['title_original'] as String?,
      cover: j['cover'] as String?,
      banner: j['banner'] as String?,
      url: _showUrl(anilistId),
      type: ProviderType.anime,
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

  Future<List<HomeSection>> home() async {
    try {
      final r = await _dio.get<Map<String, dynamic>>('/api/v1/home');
      final rows = (r.data?['rows'] as List?) ?? const [];
      return [
        for (final row in rows.cast<Map<String, dynamic>>())
          HomeSection(
            title: (row['title'] ?? '') as String,
            items: [
              for (final it in (row['items'] as List? ?? const [])
                  .cast<Map<String, dynamic>>())
                item(it),
            ],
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
    int? year,
    String sort = 'popular',
    int page = 1,
    int perPage = 30,
  }) async {
    try {
      final r = await _dio.get<Map<String, dynamic>>(
        '/api/v1/catalog',
        queryParameters: {
          if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
          if (genre != null) 'genre': genre,
          if (formatCode != null) 'format': formatCode,
          if (statusCode != null) 'status': statusCode,
          if (year != null) 'year': year,
          'sort': sort,
          'page': page,
          'per_page': perPage,
        },
      );
      final items = [
        for (final it in (r.data?['items'] as List? ?? const [])
            .cast<Map<String, dynamic>>())
          item(it),
      ];
      return (items: items, total: ((r.data?['total'] as num?) ?? 0).toInt());
    } catch (e) {
      debugPrint('[catalogue] catalog failed: $e');
      rethrow;
    }
  }

  /// Full title with characters and the server-side source matches.
  Future<Map<String, dynamic>?> title(int anilistId) async {
    final r = await _dio.get<Map<String, dynamic>>(
      '/api/v1/titles/by-anilist/$anilistId',
    );
    return r.data;
  }

  MediaDetail detail(
    Map<String, dynamic> j, {
    required String url,
    List<Episode> episodes = const [],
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
      type: ProviderType.anime,
      sourceId: ZmodeIds.sourceId,
      score: j['score'] == null ? null : ((j['score'] as num) * 10).round(),
      format: j['format'] as String?,
      durationMins: (j['duration_min'] as num?)?.toInt(),
      startDate: DateTime.tryParse((j['start_date'] as String?) ?? ''),
      endDate: DateTime.tryParse((j['end_date'] as String?) ?? ''),
      malId: (j['id_mal'] as num?)?.toInt(),
      castMembers: [
        for (final c in chars)
          CastMember(
            name: (c['name'] ?? '') as String,
            role: c['role'] as String?,
            photo: c['image'] as String?,
          ),
      ],
      cast: [for (final c in chars) (c['name'] ?? '') as String],
      synonyms: const [],
    );
  }
}
