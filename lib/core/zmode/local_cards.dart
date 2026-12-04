import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../metadata/tmdb.dart';
import '../models/media_item.dart';
import '../models/provider_info.dart';
import 'catalogue_card.dart';
import 'zmode_ids.dart';

/// The «Карточки» deck, built on the phone from the same free sources the
/// catalogue already uses: Shikimori for anime, TMDB for films and series.
///
/// It used to be one server request that shuffled Postgres rows; after the
/// app stopped depending on our VPS the deck had to come from somewhere
/// local. The pool is fetched once and reshuffled per [seed], so a refresh
/// costs nothing and a swipe back to the same seed shows the same deck.
class LocalCardsService {
  LocalCardsService({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  static const String _shikiImg = 'https://shikimori.io';
  static const String _ua = 'Hataru/1.0';

  /// The pool outlives a single screen visit: browsing the deck for a minute
  /// must not hammer either API. Ten minutes keeps the feed feeling fresh.
  static List<CatalogueCard>? _pool;
  static DateTime _poolAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<List<CatalogueCard>> cards({int limit = 20, int? seed}) async {
    final pool = await _loadPool();
    if (pool.isEmpty) return const [];
    final rnd = Random(seed ?? DateTime.now().millisecondsSinceEpoch % 100000);
    final shuffled = [...pool]..shuffle(rnd);
    return shuffled.take(limit).toList();
  }

  /// Round-robin merge of the per-source pools, so the deck is never one wall
  /// of anime or one wall of films.
  ///
  /// The guard is the LONGEST list. The first version of this used
  /// `while (lists.any((l) => l.isNotEmpty))`, which never ended: nothing
  /// ever emptied a list and `index` was never a loop condition — the Cards
  /// tab sat on a spinner and burned the UI thread until Android killed the
  /// app (screenshots of the frozen frame, ANR 2026-12-04).
  static List<T> interleave<T>(List<List<T>> lists) {
    var longest = 0;
    for (final l in lists) {
      if (l.length > longest) longest = l.length;
    }
    final out = <T>[];
    for (var index = 0; index < longest; index++) {
      for (final l in lists) {
        if (index < l.length) out.add(l[index]);
      }
    }
    return out;
  }

  Future<List<CatalogueCard>> _loadPool() async {
    final now = DateTime.now();
    final hit = _pool;
    if (hit != null && now.difference(_poolAt).inMinutes < 10) return hit;

    final parts = await Future.wait([
      _anime().catchError((e) {
        debugPrint('[cards] anime failed: $e');
        return const <CatalogueCard>[];
      }),
      _tmdbList(kind: ZKind.movie).catchError((e) {
        debugPrint('[cards] movie failed: $e');
        return const <CatalogueCard>[];
      }),
      _tmdbList(kind: ZKind.tv).catchError((e) {
        debugPrint('[cards] tv failed: $e');
        return const <CatalogueCard>[];
      }),
    ]);
    // Interleave the three sources so a deck is never one wall of anime or
    // one wall of films.
    final mixed = <CatalogueCard>[];
    final lists = [
      for (final p in parts) [...p]..shuffle(),
    ];
    mixed.addAll(interleave(lists));
    if (mixed.isNotEmpty) {
      _pool = mixed;
      _poolAt = now;
    }
    return mixed;
  }

  /// Shikimori reaches anime with Russian names and synopses, and its ids are
  /// MAL ids — exactly what the catalogue's detail route already resolves.
  ///
  /// Both of its domains are tried with a hard timeout: one of them can sit
  /// silent on a carrier that blocks it, and without a timeout that hung
  /// request held the whole deck on a spinner forever (the deck waits for all
  /// three pools before it shows anything).
  Future<List<CatalogueCard>> _anime() async {
    var rows = const <dynamic>[];
    for (final host in const [
      'https://shikimori.io',
      'https://shikimori.one',
    ]) {
      try {
        final res = await _dio.get<dynamic>(
          '$host/api/animes',
          queryParameters: {
            'limit': 50,
            'order': 'popularity',
            'kind': 'tv,movie,ova,ona',
            'censored': 'true',
          },
          options: Options(
            headers: {'User-Agent': _ua, 'Accept': 'application/json'},
            connectTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 12),
            sendTimeout: const Duration(seconds: 8),
            validateStatus: (s) => s != null && s < 500,
          ),
        );
        final data = res.data;
        if (data is List && data.isNotEmpty) {
          rows = data;
          break;
        }
      } catch (_) {
        // Try the other domain — a blocked host usually answers on the twin.
      }
    }
    final out = <CatalogueCard>[];
    for (final raw in rows) {
      if (raw is! Map) continue;
      final j = Map<String, dynamic>.from(raw);
      final id = j['id'];
      final malId = id is int ? id : int.tryParse('$id');
      if (malId == null) continue;
      final ru = (j['russian'] as String?)?.trim() ?? '';
      final name = (j['name'] as String?)?.trim() ?? '';
      final title = ru.isNotEmpty ? ru : name;
      if (title.isEmpty) continue;
      final image = j['image'];
      final cover = image is Map
          ? _abs((image['original'] ?? image['preview']) as String?)
          : null;
      if (cover == null) continue;
      final description = _clean((j['description'] as String?) ?? '');
      final genres = [
        for (final g in (j['genres'] as List? ?? const []))
          if (g is Map && ((g['russian'] ?? g['name']) as String?) != null)
            ((g['russian'] ?? g['name']) as String).trim(),
      ].where((g) => g.isNotEmpty).toList();
      if (description.length < 40 && genres.length < 2) continue;
      final scoreRaw = j['score'];
      final score = scoreRaw is num ? scoreRaw.toDouble() : null;
      final aired = (j['aired_on'] as String?) ?? '';
      final year = int.tryParse(aired.length >= 4 ? aired.substring(0, 4) : '');
      out.add(
        CatalogueCard(
          item: MediaItem(
            id: 'mal:$malId',
            title: title,
            englishTitle: name.isNotEmpty && name != title ? name : null,
            cover: cover,
            coverHeaders: const {'Referer': '$_shikiImg/'},
            banner: cover,
            url: ZmodeIds.showUrl(ZCanonical(ZKind.anime, 'mal:$malId')),
            type: ProviderType.anime,
            sourceId: ZmodeIds.sourceId,
            malId: malId,
            genres: genres,
            score: score == null ? null : (score * 10).round(),
          ),
          description: description.isEmpty ? null : description,
          format: _shikiFormat((j['kind'] as String?) ?? ''),
          year: year,
          score: score,
        ),
      );
    }
    return out;
  }

  Future<List<CatalogueCard>> _tmdbList({required ZKind kind}) async {
    final isTv = kind == ZKind.tv;
    final path = isTv ? '/tv/popular' : '/movie/popular';
    final genres = await _genres(isTv: isTv);
    final out = <CatalogueCard>[];
    for (var page = 1; page <= 3; page++) {
      final data = await _tmdbGet(path, {'language': 'ru-RU', 'page': page});
      final rows = (data?['results'] as List?) ?? const [];
      for (final raw in rows) {
        if (raw is! Map) continue;
        final j = Map<String, dynamic>.from(raw);
        final id = (j['id'] as num?)?.toInt();
        if (id == null || id <= 0) continue;
        final ru = isTv
            ? ((j['name'] as String?) ?? '').trim()
            : ((j['title'] as String?) ?? '').trim();
        final original = isTv
            ? ((j['original_name'] as String?) ?? '').trim()
            : ((j['original_title'] as String?) ?? '').trim();
        final title = ru.isNotEmpty ? ru : original;
        if (title.isEmpty) continue;
        final poster = (j['poster_path'] as String?) ?? '';
        if (poster.isEmpty) continue;
        final backdrop = (j['backdrop_path'] as String?) ?? '';
        final description = _clean((j['overview'] as String?) ?? '');
        final genreIds = (j['genre_ids'] as List? ?? const []);
        final names = [
          for (final g in genreIds)
            if (genres[g] != null) genres[g]!,
        ];
        if (description.length < 40 && names.length < 2) continue;
        final date = isTv
            ? ((j['first_air_date'] as String?) ?? '')
            : ((j['release_date'] as String?) ?? '');
        final year = int.tryParse(date.length >= 4 ? date.substring(0, 4) : '');
        final vote = (j['vote_average'] as num?)?.toDouble();
        final cardKind = isTv ? ZKind.tv : ZKind.movie;
        out.add(
          CatalogueCard(
            item: MediaItem(
              id: 'tmdb:$id',
              title: title,
              englishTitle: original.isNotEmpty && original != title
                  ? original
                  : null,
              cover: '${Tmdb.img}/w500$poster',
              banner: backdrop.isEmpty ? null : '${Tmdb.img}/w780$backdrop',
              url: ZmodeIds.showUrl(ZCanonical(cardKind, 'tmdb:$id')),
              type: ProviderType.movie,
              sourceId: ZmodeIds.sourceId,
              tmdbId: id,
              tmdbIsTv: isTv,
              genres: names,
              score: vote == null || vote <= 0 ? null : (vote * 10).round(),
            ),
            description: description.isEmpty ? null : description,
            format: isTv ? 'Сериал' : 'Фильм',
            year: year,
            score: vote,
          ),
        );
      }
    }
    return out;
  }

  Future<Map<int, String>> _genres({required bool isTv}) async {
    final key = isTv ? 'tv' : 'movie';
    final cached = _genreCache[key];
    if (cached != null) return cached;
    final data = await _tmdbGet('/genre/$key/list', {'language': 'ru-RU'});
    final map = <int, String>{
      for (final g in ((data?['genres'] as List?) ?? const []))
        if (g is Map && g['id'] is num)
          (g['id'] as num).toInt(): (g['name'] as String?) ?? '',
    };
    _genreCache[key] = map;
    return map;
  }

  static final Map<String, Map<int, String>> _genreCache = {};

  Future<Map<String, dynamic>?> _tmdbGet(
    String path,
    Map<String, dynamic> query,
  ) async {
    for (final host in [Tmdb.base, 'https://${Tmdb.fallbackHost}/3']) {
      try {
        final res = await _dio.get<dynamic>(
          '$host$path',
          queryParameters: {...query, 'api_key': Tmdb.apiKey},
          options: Options(
            connectTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 15),
            sendTimeout: const Duration(seconds: 8),
          ),
        );
        final data = res.data;
        if (data is Map) return Map<String, dynamic>.from(data);
      } catch (_) {
        // Try TMDB's alternate host — some networks hijack the main one.
      }
    }
    return null;
  }

  static String _shikiFormat(String kind) => switch (kind) {
    'tv' => 'ТВ',
    'movie' => 'Фильм',
    'ova' => 'OVA',
    'ona' => 'ONA',
    'special' => 'Спешл',
    _ => kind.toUpperCase(),
  };

  static String? _abs(String? path) {
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('http')) return path;
    return '$_shikiImg$path';
  }

  static String _clean(String raw) {
    if (raw.isEmpty) return '';
    return raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll(RegExp(r'\[[^\]]*\]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
