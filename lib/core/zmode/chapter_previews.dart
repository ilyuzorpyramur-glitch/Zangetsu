import 'dart:async';

import '../di/injector.dart';
import '../repository/source_repository.dart';

/// First page of a chapter, used as the chapter row's preview.
///
/// A reading title's chapter list is a list of urls; the source only reveals
/// its pictures when the chapter is opened (`SourceRepository.pages`), and no
/// per-chapter thumbnail exists anywhere — not in MangaBuff's markup, not in the
/// catalogue. So the preview IS the first page: fetched once per chapter, one
/// request, cached for the session and shared between list rebuilds.
///
/// Concurrency is capped: a long chapter list lays out ~12 rows at once, and a
/// source that gets twelve simultaneous page requests answers with rate limits.
class ChapterPreviews {
  ChapterPreviews._();

  static final ChapterPreviews instance = ChapterPreviews._();

  static const int _maxInFlight = 3;
  static const int _cacheLimit = 400;

  final Map<String, String> _pages = {};
  final Map<String, Future<String?>> _inFlight = {};
  int _running = 0;
  final List<Completer<void>> _waiting = [];

  /// Already-known preview for [chapterUrl], or null.
  String? cached(String chapterUrl) => _pages[chapterUrl];

  /// Preview url for one chapter; null when the source has nothing to show (or
  /// the request failed — a missing preview must never break a row).
  Future<String?> firstPage(String chapterUrl, String sourceId) {
    final hit = _pages[chapterUrl];
    if (hit != null) return Future.value(hit);
    final running = _inFlight[chapterUrl];
    if (running != null) return running;
    final future = _load(chapterUrl, sourceId);
    _inFlight[chapterUrl] = future;
    return future;
  }

  Future<String?> _load(String chapterUrl, String sourceId) async {
    await _acquire();
    try {
      final pages =
          await sl<SourceRepository>().pages(chapterUrl, sourceId: sourceId);
      if (pages.isEmpty) return null;
      final url = pages.first.url;
      if (url.isEmpty) return null;
      if (_pages.length >= _cacheLimit) _pages.remove(_pages.keys.first);
      _pages[chapterUrl] = url;
      return url;
    } catch (_) {
      return null;
    } finally {
      _release();
      _inFlight.remove(chapterUrl);
    }
  }

  Future<void> _acquire() {
    if (_running < _maxInFlight) {
      _running++;
      return Future.value();
    }
    final c = Completer<void>();
    _waiting.add(c);
    return c.future;
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeAt(0).complete();
    } else {
      _running--;
    }
  }
}
