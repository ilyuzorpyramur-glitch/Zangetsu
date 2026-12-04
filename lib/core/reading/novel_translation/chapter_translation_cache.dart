import 'package:hive/hive.dart';

import '../../models/page_content.dart';

/// The translated text of one chapter, kept on the phone.
///
/// The reader asks Google for the whole chapter once (through our API, which
/// caches the paragraphs on its side too) and gets the finished text back in
/// one answer. This box is what makes the *second* open free of any network:
/// the chapter is keyed by `source | chapter | language`, so opening the same
/// chapter offline shows the same translation instead of an error.
///
/// Per-paragraph keys stay in `ParagraphTranslator`'s own box for the fallback
/// path (a phone that cannot reach our API); this one is whole-chapter only,
/// because that is what the reader actually shows.
class ChapterTranslationCache {
  ChapterTranslationCache._();

  static const String boxName = 'novel_chapter_tx_v1';

  static Box<String>? _box;

  static Future<Box<String>?> _open() async {
    final box = _box;
    if (box != null && box.isOpen) return box;
    try {
      _box = await Hive.openBox<String>(boxName);
      return _box;
    } on Object {
      return null;
    }
  }

  static String key({
    required String sourceId,
    required String chapterKey,
    required String target,
  }) =>
      '$sourceId|$chapterKey|$target';

  /// The stored translation of a chapter, or null when there is none.
  static Future<ChapterText?> read({
    required String sourceId,
    required String chapterKey,
    required String target,
    String? title,
    String? folder,
  }) async {
    final box = await _open();
    if (box == null) return null;
    final html = box.get(key(sourceId: sourceId, chapterKey: chapterKey, target: target));
    if (html == null || html.trim().isEmpty) return null;
    return ChapterText(html: html, title: title, folder: folder);
  }

  /// Keeps a finished translation; a cache write must never fail the read.
  static Future<void> write({
    required String sourceId,
    required String chapterKey,
    required String target,
    required String html,
  }) async {
    if (html.trim().isEmpty) return;
    final box = await _open();
    if (box == null) return;
    try {
      await box.put(
        key(sourceId: sourceId, chapterKey: chapterKey, target: target),
        html,
      );
    } on Object {
      // Full or locked disk: the chapter still shows, it just is not kept.
    }
  }
}
