import 'package:flutter/foundation.dart';

import '../models/media_detail.dart';
import '../models/media_item.dart';
import '../repository/source_repository.dart';
import 'remote_catalogue.dart';

/// A Russian source that carries this manga, already checked against it.
class MangaSourceMatch {
  const MangaSourceMatch({
    required this.sourceId,
    required this.slug,
    required this.detail,
  });

  final String sourceId;

  /// The slug on that source — what the catalogue stores as the mapping.
  final String slug;
  final MediaDetail detail;
}

/// Finds a manga on the Russian sources from the phone.
///
/// MangaLib and MangaBuff are geoblocked to Russia and ban server IPs, so the
/// catalogue server can never ask them anything. The phone searches them by
/// name — the Russian title first, then the original/English/alternative
/// names the server sends in `alt_titles` — and this class decides which hit
/// is the same work:
///
///  * the name has to match (exact after normalisation, or one name wholly
///    contained in the other, or a high character ratio);
///  * when the source reports a year, it has to be within a year of ours —
///    that is what keeps «Человек-бензопила 2» (2022) from being glued to
///    «Человек-бензопила» (2018) when both names contain each other;
///  * when neither year is known, only an exact name match is trusted.
///
/// Sources are asked one at a time, in [orderedSources], and the first
/// confirmed hit wins. Nothing here retries in parallel: a handful of
/// sequential requests is what a reader costs, and a burst is what gets an IP
/// banned.
class MangaSourceResolver {
  MangaSourceResolver(this._sources, this._remote);

  final SourceRepository _sources;
  final RemoteCatalogue _remote;

  /// Tried in this order. MangaLib is the largest Russian base; MangaBuff
  /// covers part of what MangaLib drops for licensing. MangaDex stays in the
  /// catalogue's own `source_links` as the reserve.
  static const List<String> orderedSources = ['mangalib', 'mangabuff'];

  /// At most this many distinct name queries per source — a miss costs three
  /// requests, not ten.
  static const int _maxQueries = 3;

  Future<MangaSourceMatch?> resolve({
    required MediaDetail meta,
    int? anilistId,
    String category = 'sub',
    bool Function()? abandoned,
  }) async {
    final queries = _queries(meta);
    if (queries.isEmpty) return null;
    final wantYear = int.tryParse(meta.year ?? '');
    for (final sourceId in orderedSources) {
      if (abandoned?.call() ?? false) return null;
      for (final query in queries) {
        if (abandoned?.call() ?? false) return null;
        List<MediaItem> results;
        try {
          results = await _sources.search(query, sourceId: sourceId);
        } catch (e) {
          debugPrint('[manga-source] $sourceId search "$query" failed: $e');
          break; // a source that throws (geoblock, 403) will throw for every query
        }
        debugPrint('[manga-source] $sourceId "$query" → ${results.length}');
        final candidates = _rank(results, queries);
        for (final candidate in candidates.take(2)) {
          if (abandoned?.call() ?? false) return null;
          try {
            final d = await _sources.detail(
              candidate.url,
              category: category,
              sourceId: sourceId,
            );
            if (!_confirmed(d, queries, wantYear)) {
              debugPrint(
                '[manga-source] $sourceId "${d.title}" rejected '
                '(year=${d.year} want=$wantYear)',
              );
              continue;
            }
            final slug = SlugOf.mangaUrl(candidate.url) ?? d.id;
            if (anilistId != null && anilistId > 0) {
              // Fire-and-forget: the catalogue keeps the mapping so the next
              // open needs no search at all.
              unawaitedReport(_remote, anilistId, sourceId, slug, d);
            }
            debugPrint('[manga-source] $sourceId MATCHED "${d.title}" → $slug');
            return MangaSourceMatch(sourceId: sourceId, slug: slug, detail: d);
          } catch (e) {
            debugPrint('[manga-source] $sourceId detail ${candidate.url}: $e');
          }
        }
      }
    }
    return null;
  }

  void unawaitedReport(
    RemoteCatalogue remote,
    int anilistId,
    String sourceId,
    String slug,
    MediaDetail detail,
  ) {
    remote
        .reportMangaSource(
          anilistId: anilistId,
          sourceId: sourceId,
          slug: slug,
          titleOnSource: detail.title,
          year: int.tryParse(detail.year ?? ''),
        )
        .catchError((Object e) {
          debugPrint('[manga-source] report failed: $e');
        });
  }

  /// The names to search, in order: the card's own Russian title, then the
  /// original/English/alternative names. De-duplicated after normalisation so
  /// "Chainsaw Man" listed twice costs one search.
  static List<String> _queries(MediaDetail meta) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in [
      meta.title,
      meta.englishTitle,
      ...meta.synonyms,
    ]) {
      final q = (raw ?? '').trim();
      if (q.length < 2) continue;
      if (!seen.add(normaliseTitle(q))) continue;
      out.add(q);
      if (out.length == _maxQueries) break;
    }
    return out;
  }

  /// Words that mark a *different* work built on top of a title: a doujinshi,
  /// an artbook, a guide, a prototype. A source title that is our name plus
  /// one of these is not our manga, however close the name looks — this is
  /// what kept «Семья шпиона: Додзинси» from being glued to «Семья шпиона»
  /// (MangaLib no longer carries the licensed original at all).
  static const Set<String> _derivativeMarkers = {
    'додзинси', 'додзин', 'doujinshi', 'артбук', 'artbook', 'фанбук', 'fanbook',
    'гайд', 'guide', 'гайдэн', 'gaiden', 'омакэ', 'omake', 'антология',
    'anthology', 'сборник', 'наброски', 'sketches', 'прототип', 'prototype',
    'спецвыпуск', 'фанарт', 'fanart', 'кроссовер', 'crossover', 'новелла',
    'novel', 'ранобэ', 'light novel', 'арт', 'art',
  };

  /// Candidates that pass the name check, best first.
  ///
  /// Two tiers, and the tiers do not mix: an exact name always wins, and when
  /// one exists nothing weaker is tried. Only when no exact hit is present do
  /// "our name + a subtitle" hits count, and then the added words must not be
  /// a [_derivativeMarkers] marker.
  static List<MediaItem> _rank(List<MediaItem> results, List<String> queries) {
    final exact = <MediaItem>[];
    final contained = <({MediaItem item, double score})>[];
    for (final item in results) {
      final names = [item.title, if (item.englishTitle != null) item.englishTitle!];
      var bestExact = false;
      var best = 0.0;
      for (final name in names) {
        for (final q in queries) {
          final s = nameScore(name, q);
          if (s >= 0.999) bestExact = true;
          if (s > best) best = s;
        }
      }
      if (bestExact) {
        exact.add(item);
      } else if (best >= 0.82 && !_addsMarker(names, queries)) {
        contained.add((item: item, score: best));
      }
    }
    if (exact.isNotEmpty) return exact;
    contained.sort((a, b) => b.score.compareTo(a.score));
    return [for (final c in contained) c.item];
  }

  /// True when a source name is one of our queries plus extra words that name
  /// a derivative work (doujinshi, artbook, guide…).
  static bool _addsMarker(List<String> names, List<String> queries) {
    for (final name in names) {
      final norm = normaliseTitle(name).split(' ');
      for (final q in queries) {
        final qn = normaliseTitle(q).split(' ');
        if (qn.isEmpty || qn.length >= norm.length) continue;
        // Only the "query is a prefix of the name" shape can be a subtitle.
        var prefix = true;
        for (var i = 0; i < qn.length; i++) {
          if (norm[i] != qn[i]) {
            prefix = false;
            break;
          }
        }
        if (!prefix) continue;
        final extra = norm.sublist(qn.length);
        for (final marker in _derivativeMarkers) {
          if (extra.contains(marker) || extra.join(' ').contains(marker)) {
            return true;
          }
        }
      }
    }
    return false;
  }

  /// The source's own card has to agree with ours before its chapters are
  /// shown: same name (or our name plus a clean subtitle), and the year within
  /// one when both sides know it.
  static bool _confirmed(MediaDetail detail, List<String> queries, int? want) {
    final names = [detail.title, if (detail.englishTitle != null) detail.englishTitle!];
    var best = 0.0;
    var exact = false;
    for (final name in names) {
      for (final q in queries) {
        final s = nameScore(name, q);
        if (s >= 0.999) exact = true;
        if (s > best) best = s;
      }
    }
    if (_addsMarker(names, queries)) return false;
    if (!exact && best < 0.82) return false;
    final got = int.tryParse(detail.year ?? '');
    if (got != null && want != null) return (got - want).abs() <= 1;
    // One side without a year: only an exact name match is trusted, otherwise
    // a sequel or a same-name spin-off could slip through.
    return exact;
  }

  /// Lower-cased, ё→е, punctuation and decorations flattened to single spaces.
  static String normaliseTitle(String s) => s
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(RegExp(r'''[\[\]\(\)\{\}«»"“”'’`]'''), ' ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// 0…1 similarity of two names.
  ///
  /// Exact after normalisation is 1. A name wholly contained in another (the
  /// source adds a subtitle: «Фрирен» vs «Фрирен, провожающая в последний
  /// путь») scores by how much of the longer one it covers, so a one-word
  /// match does not look like a full one.
  static double nameScore(String a, String b) {
    final x = normaliseTitle(a), y = normaliseTitle(b);
    if (x.isEmpty || y.isEmpty) return 0;
    if (x == y) return 1;
    final tx = x.split(' '), ty = y.split(' ');
    final sx = tx.toSet(), sy = ty.toSet();
    final common = sx.intersection(sy).length;
    final contained = common == sx.length || common == sy.length;
    final jaccard = common / sx.union(sy).length;
    final lcs = _lcsRatio(x, y);
    final score = contained ? (0.5 + 0.5 * jaccard) : (0.6 * jaccard + 0.4 * lcs);
    // Sequel guard: «… 2» never equals «…» unless the number is on both sides.
    final nx = RegExp(r'\d+$').firstMatch(x)?.group(0);
    final ny = RegExp(r'\d+$').firstMatch(y)?.group(0);
    if (nx != ny && (nx != null || ny != null)) {
      return score < 0.9 ? score * 0.6 : score;
    }
    return score;
  }

  static double _lcsRatio(String a, String b) {
    final n = a.length, m = b.length;
    if (n == 0 || m == 0) return 0;
    if (n > 400 || m > 400) return 0.5;
    var prev = List<int>.filled(m + 1, 0);
    var cur = List<int>.filled(m + 1, 0);
    for (var i = 1; i <= n; i++) {
      for (var j = 1; j <= m; j++) {
        cur[j] = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1)
            ? prev[j - 1] + 1
            : (prev[j] > cur[j - 1] ? prev[j] : cur[j - 1]);
      }
      final t = prev;
      prev = cur;
      cur = t;
      for (var j = 0; j <= m; j++) {
        cur[j] = 0;
      }
    }
    return prev[m] / (n > m ? n : m);
  }
}

/// Slug out of a provider url (`mangalib://manga/<slug>`).
class SlugOf {
  static String? mangaUrl(String url) {
    final m = RegExp(r'^(?:mangalib|mangabuff)://manga/([^/?#]+)')
        .firstMatch(url);
    return m == null ? null : Uri.decodeComponent(m.group(1)!);
  }
}
