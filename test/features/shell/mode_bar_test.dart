import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/mode/content_mode.dart';
import 'package:watch_app/core/zmode/zmode_prefs.dart';
import 'package:watch_app/features/shell/mode_bar.dart';

void main() {
  testWidgets('leads with three groups and shows the open group\'s sections', (t) async {
    ContentMode? mode;
    StreamKind? kind;
    await t.pumpWidget(MaterialApp(home: Scaffold(
      body: ModeBar(
        open: true,
        current: (ContentMode.anime, StreamKind.anime),
        onPicked: (m, k) { mode = m; kind = k; },
      ),
    )));
    // Groups, not a strip of ten sections.
    expect(find.text('Movies/TV'), findsOneWidget);
    expect(find.text('Manga/Comics'), findsOneWidget);
    expect(find.text('Novels/Books'), findsOneWidget);
    // The open group's own sections sit under them.
    expect(find.text('Anime'), findsOneWidget);
    expect(find.text('Manga'), findsNothing);
    expect(find.text('Novel'), findsNothing);
    expect(find.text('Sources'), findsNothing);
    await t.tap(find.text('Movie/TV'));
    expect(mode, ContentMode.anime);
    expect(kind, StreamKind.movie);
    // Picking a group opens its first section; the host rebuilds the bar with
    // the new mode, which is where its own sub-row comes from.
    await t.tap(find.text('Manga/Comics'));
    expect(mode, ContentMode.manga);
  });

  testWidgets('closed bar ignores taps', (t) async {
    var picked = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(
      body: ModeBar(
        open: false,
        current: (ContentMode.anime, StreamKind.anime),
        onPicked: (_, _) => picked++,
      ),
    )));
    await t.tap(find.text('Anime'), warnIfMissed: false);
    expect(picked, 0);
  });
}
