// Live check of the phone-side chapter translator, run from a desktop VM:
//   dart run tool/tx_check.dart
// It proves the Google keyless endpoint answers, that paragraphs keep their
// order and that a second run is served from the local Hive cache.
import 'dart:io';

import 'package:hive/hive.dart';
import 'package:watch_app/core/reading/novel_translation/paragraph_translator.dart';

Future<void> main() async {
  final dir = await Directory.systemTemp.createTemp('hataru_tx');
  Hive.init(dir.path);
  final translator = ParagraphTranslator();
  const html = '<p>The boy walked into the forest.</p>'
      '<p>He found a strange stone that glowed in the dark.</p>'
      '<p>He put it in his pocket and went home.</p>';
  final started = DateTime.now();
  final first = await translator.translate(
    html: html,
    sourceId: 'check',
    chapterKey: 'check://chapter/1/1:1',
    target: 'ru',
    sourceLang: 'en',
  );
  final took = DateTime.now().difference(started).inMilliseconds;
  stdout.writeln('first: ${took}ms fallback=${translator.usedServerFallback}');
  stdout.writeln(first.html);
  final again = DateTime.now();
  final second = await translator.translate(
    html: html,
    sourceId: 'check',
    chapterKey: 'check://chapter/1/1:1',
    target: 'ru',
    sourceLang: 'en',
  );
  stdout.writeln('cached: ${DateTime.now().difference(again).inMilliseconds}ms '
      'same=${second.html == first.html}');
  await Hive.close();
}
