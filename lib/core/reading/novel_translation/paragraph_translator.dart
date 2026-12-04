import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:hive/hive.dart';

import '../../models/page_content.dart';
import 'novel_translation_client.dart';

/// Paragraph-by-paragraph translation of a chapter, on the phone.
///
/// Why it moved off the VPS: a 1 vCore server paid for every paragraph every
/// reader opened. Here the phone does the work with Google's keyless endpoint
/// (`translate_a/single`, no API key, no billing) and keeps every translated
/// paragraph in a local Hive box. The cache key is
/// `source | chapter | paragraph hash | language`, so re-opening the same
/// chapter — or the same paragraph in a different chapter — is served from
/// disk with no network at all.
///
/// The server endpoint stays as the fallback: if Google is unreachable from
/// the phone's network (a blocked route, a captive portal), the whole chapter
/// goes to `/api/v1/ranobe/translate` once, exactly as before.
class ParagraphTranslator {
  ParagraphTranslator({Dio? dio}) : _dio = dio ?? Dio();

  /// Google's public endpoint. `client=gtx` is what the web widget uses; it
  /// needs no key. A POST keeps a long paragraph out of a URL.
  static const String endpoint =
      'https://translate.googleapis.com/translate_a/single';

  static const String boxName = 'novel_tx_v1';

  /// Paragraphs in flight at once. The endpoint is fast (~100 ms) but not
  /// unlimited: five keeps a 200-paragraph chapter under a couple of seconds
  /// without tripping its rate limit.
  static const int _parallel = 5;

  final Dio _dio;

  Box<String>? _box;
  bool _fallback = false;

  /// The local cache, or null when Hive cannot be opened (a locked or full
  /// disk): translation then still works, it is just not kept.
  Future<Box<String>?> _cache() async {
    final box = _box;
    if (box != null && box.isOpen) return box;
    try {
      final opened = await Hive.openBox<String>(boxName);
      _box = opened;
      return opened;
    } on Object {
      return null;
    }
  }

  static String _hash(String text) =>
      sha256.convert(utf8.encode(text)).toString().substring(0, 20);

  static String cacheKey({
    required String sourceId,
    required String chapterKey,
    required String paragraph,
    required String target,
  }) =>
      '$sourceId|$chapterKey|$target|${_hash(paragraph)}';

  /// Paragraphs of a chapter as plain text, in reading order.
  ///
  /// RanobeLib (and most sources) wrap every paragraph in `<p>`; a chapter
  /// that has none is split on blank lines. Anything that still has no
  /// paragraphs is translated as one block.
  static List<String> paragraphs(String html) {
    final out = <String>[];
    final re = RegExp(r'<p[^>]*>([\s\S]*?)</p>', caseSensitive: false);
    for (final m in re.allMatches(html)) {
      // A <br> inside one <p> is one paragraph, not two: its line break is a
      // space once the block is a paragraph of its own.
      final text = _plain(m.group(1) ?? '').replaceAll(RegExp(r'\s+'), ' ');
      if (text.isNotEmpty) out.add(text);
    }
    if (out.isNotEmpty) return out;
    final stripped = _plain(html);
    if (stripped.isEmpty) return const [];
    return stripped
        .split(RegExp(r'\n\s*\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  static String _plain(String fragment) {
    var text = fragment
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    return text.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
  }

  static String _html(List<String?> paragraphs) {
    final buffer = StringBuffer();
    for (final p in paragraphs) {
      if (p == null || p.trim().isEmpty) continue;
      buffer.writeln('<p>${const HtmlEscape(HtmlEscapeMode.element).convert(p)}</p>');
    }
    return buffer.toString();
  }

  /// Translate one paragraph through Google's keyless endpoint.
  Future<String> _google(String text, String source, String target) async {
    final response = await _dio.post<String>(
      endpoint,
      queryParameters: {
        'client': 'gtx',
        'sl': source,
        'tl': target,
        'dt': 't',
      },
      data: {'q': text},
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
        sendTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
    final body = jsonDecode(response.data ?? 'null');
    if (body is! List || body.isEmpty || body.first is! List) {
      throw const NovelTranslationException('google: bad answer');
    }
    final parts = (body.first as List)
        .map((row) => row is List && row.isNotEmpty ? '${row.first}' : '')
        .join();
    final out = parts.trim();
    if (out.isEmpty) throw const NovelTranslationException('google: empty');
    return out;
  }

  /// Translates a chapter, emitting partial results as paragraphs land.
  ///
  /// [onProgress] receives the chapter rebuilt from the paragraphs translated
  /// so far; a length of zero means nothing finished yet. Every finished
  /// paragraph is cached before it is reported, so an interrupted translation
  /// (app closed mid-chapter) resumes where it stopped next time.
  Future<ChapterText> translate({
    required String html,
    required String sourceId,
    required String chapterKey,
    required String target,
    required String sourceLang,
    String? title,
    String? folder,
    void Function(ChapterText partial, int done, int total)? onProgress,
  }) async {
    final source = sourceLang == 'auto'
        ? NovelTranslationClient.detect(html)
        : sourceLang;
    final blocks = paragraphs(html);
    if (blocks.isEmpty) {
      throw const NovelTranslationException('no paragraphs');
    }
    final box = await _cache();
    final translated = List<String?>.filled(blocks.length, null);
    final todo = <int>[];
    for (var i = 0; i < blocks.length; i++) {
      final key = cacheKey(
        sourceId: sourceId,
        chapterKey: chapterKey,
        paragraph: blocks[i],
        target: target,
      );
      final hit = box?.get(key);
      if (hit != null && hit.isNotEmpty) {
        translated[i] = hit;
      } else {
        todo.add(i);
      }
    }

    var done = blocks.length - todo.length;
    if (done > 0 && onProgress != null) {
      onProgress(
        ChapterText(
          html: _html(translated),
          title: title,
          folder: folder,
        ),
        done,
        blocks.length,
      );
    }
    if (todo.isEmpty) {
      return ChapterText(html: _html(translated), title: title, folder: folder);
    }

    var next = 0;
    var failed = false;

    Future<void> worker() async {
      while (!failed) {
        final index = next++;
        if (index >= todo.length) return;
        final i = todo[index];
        final text = blocks[i];
        try {
          final out = await _google(text, source, target);
          translated[i] = out;
          try {
            await box?.put(
              cacheKey(
                sourceId: sourceId,
                chapterKey: chapterKey,
                paragraph: text,
                target: target,
              ),
              out,
            );
          } on Object {
            // A cache write must never fail the translation itself.
          }
          done++;
          final step = blocks.length >= 20 ? blocks.length ~/ 20 : 1;
          if (onProgress != null && (done % step == 0 || done == blocks.length)) {
            onProgress(
              ChapterText(
                html: _html(translated),
                title: title,
                folder: folder,
              ),
              done,
              blocks.length,
            );
          }
        } on Object {
          failed = true;
        }
      }
    }

    await Future.wait(List.generate(_parallel.clamp(1, todo.length), (_) => worker()));

    if (failed && translated.contains(null)) {
      // Google is not reachable from this network: one request to our own
      // server translates the whole chapter (and caches it there).
      _fallback = true;
      final result = await NovelTranslationClient().translate(
        html: html,
        targetLang: target,
        sourceLang: source,
      );
      return ChapterText(html: result.html, title: title, folder: folder);
    }

    return ChapterText(html: _html(translated), title: title, folder: folder);
  }

  /// True when the last [translate] call had to use the server fallback —
  /// the reader says so in its snackbar.
  bool get usedServerFallback => _fallback;
}
