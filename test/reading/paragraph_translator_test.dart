import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:watch_app/core/reading/novel_translation/paragraph_translator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('tx_cache');
    Hive.init(dir.path);
  });

  test('splits a chapter into paragraphs in reading order', () {
    const html = '<div><p>One.</p><p>Two <em>emphasised</em>.</p>'
        '<p></p><p>Three<br/>lines.</p></div>';
    expect(
      ParagraphTranslator.paragraphs(html),
      ['One.', 'Two emphasised .', 'Three lines.'],
    );
  });

  test('falls back to blank lines when there are no <p> tags', () {
    expect(
      ParagraphTranslator.paragraphs('First line.\n\nSecond line.'),
      ['First line.', 'Second line.'],
    );
  });

  test('cache key separates source, chapter, paragraph and language', () {
    final a = ParagraphTranslator.cacheKey(
      sourceId: 'ranobelib',
      chapterKey: 'ranobelib://chapter/x/1/1:2',
      paragraph: 'Same text',
      target: 'ru',
    );
    final b = ParagraphTranslator.cacheKey(
      sourceId: 'ranobelib',
      chapterKey: 'ranobelib://chapter/x/1/2:2',
      paragraph: 'Same text',
      target: 'ru',
    );
    final c = ParagraphTranslator.cacheKey(
      sourceId: 'ranobelib',
      chapterKey: 'ranobelib://chapter/x/1/1:2',
      paragraph: 'Same text',
      target: 'en',
    );
    expect(a, isNot(b));
    expect(a, isNot(c));
  });
}
