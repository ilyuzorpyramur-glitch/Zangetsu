import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/models/media_detail.dart';
import 'package:watch_app/core/theme/app_colors.dart';
import 'package:watch_app/core/zmode/remote_catalogue.dart';
import 'package:watch_app/features/detail/detail_screen.dart';
import 'package:watch_app/l10n/app_localizations.dart';

/// The details block of a title as the phone builds it: the catalogue's JSON
/// (a fixture of the live answer for «Ночь дурака»), then the same
/// `copyWith(episodes: …)` the repository runs when the source's episode list
/// arrives. The author photo and the studio logos used to disappear at that
/// step — the owner saw "нету фото автора, даже нету такой строки".
///
/// Run: `flutter test --update-goldens test/features_detail_credits_preview_test.dart`
Future<void> _loadFonts() async {
  final loader = FontLoader('Inter')..addFont(_font('assets/fonts/Inter.ttf'));
  await loader.load();
}

Future<ByteData> _font(String path) async =>
    ByteData.sublistView(await File(path).readAsBytes());

Widget _app(Widget child) => MaterialApp(
  locale: const Locale('ru'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.defaultBg,
    fontFamily: 'Inter',
  ),
  home: Scaffold(
    backgroundColor: AppColors.defaultBg,
    body: SingleChildScrollView(child: child),
  ),
);

MediaDetail _detail() {
  final json = jsonDecode(File('test/fixtures/title_3245.json').readAsStringSync())
      as Map<String, dynamic>;
  return RemoteCatalogue().detail(json, url: 'zm://anime/al:213457');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadFonts();
  });

  test('the catalogue answer carries the author and the studio pictures', () {
    final d = _detail();
    expect(d.authorPeople, hasLength(1));
    expect(d.authorPeople.single.name, 'Касуми Ясуда');
    expect(d.authorPeople.single.photo, isNotNull);
    expect(d.authorPeople.single.openable, isTrue);
    expect(d.studioCredits, hasLength(2));
    expect(d.studioCredits.first.name, 'Shaft');
    expect(
      d.studioCredits.every((s) => (s.logo ?? '').isNotEmpty),
      isTrue,
      reason: 'a studio without a logo is the grey globe the owner saw',
    );
  });

  test('the episode-list copy keeps them', () {
    // What MetadataRepository.detail does after a source answers.
    final copied = _detail().copyWith(
      episodes: const [],
      sourceId: null,
    );
    expect(copied.authorPeople, hasLength(1));
    expect(copied.studioCredits, hasLength(2));
  });

  testWidgets('the details block draws the author row and studio rows',
      (tester) async {
    tester.view.physicalSize = const Size(411, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final d = _detail().copyWith(episodes: const []);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        _app(
          Padding(
            padding: const EdgeInsets.all(16),
            child: DetailsCard(
              statusStr: 'Завершён',
              genres: d.genres,
              studios: d.studios,
              studioCredits: d.studioCredits,
              authorPeople: d.authorPeople,
              episodeCount: 12,
              year: d.year,
              detail: d,
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(find.text('Касуми Ясуда'), findsOneWidget);
    expect(find.text('Shaft'), findsOneWidget);
    await expectLater(
      find.byType(DetailsCard),
      matchesGoldenFile('goldens/detail_credits.png'),
    );
  });
}
