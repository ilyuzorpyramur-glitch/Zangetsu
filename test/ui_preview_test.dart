import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/models/media_item.dart';
import 'package:watch_app/core/models/provider_info.dart';
import 'package:watch_app/core/theme/app_colors.dart';
import 'package:watch_app/core/zmode/catalogue_card.dart';
import 'package:watch_app/core/zmode/remote_catalogue.dart';
import 'package:watch_app/features/cards/cards_screen.dart';
import 'package:watch_app/features/schedule/calendar_screen.dart';
import 'package:watch_app/l10n/app_localizations.dart';

/// Preview harness: renders the two new screens with fixed data and writes a
/// PNG of each, so the layout can be looked at without a phone.
///
/// Run: `flutter test --update-goldens test/ui_preview_test.dart`
/// The PNGs land in `test/goldens/`.
class _FakeRemote extends RemoteCatalogue {
  _FakeRemote({required this.month, required this.deck});

  final CatalogueCalendar month;
  final List<CatalogueCard> deck;

  @override
  Future<CatalogueCalendar> calendar(String month) async => this.month;

  @override
  Future<List<CatalogueCard>> cards({int limit = 20, int? seed}) async => deck;
}

MediaItem _item({
  required String id,
  required String title,
  required List<String> genres,
  required String cover,
}) => MediaItem(
  id: id,
  title: title,
  cover: cover,
  url: 'zm://anime/$id',
  type: ProviderType.anime,
  sourceId: 'zmode',
  genres: genres,
);

CatalogueCard _card({
  required String id,
  required String title,
  required String description,
  required List<String> genres,
  required String cover,
  String? format,
  int? year,
  double? score,
}) => CatalogueCard(
  item: _item(id: id, title: title, genres: genres, cover: cover),
  description: description,
  format: format,
  year: year,
  score: score,
);

Future<void> _loadFonts() async {
  final loader = FontLoader('Inter')
    ..addFont(_font('assets/fonts/Inter.ttf'));
  await loader.load();
}

Future<ByteData> _font(String path) async {
  final bytes = await File(path).readAsBytes();
  return ByteData.sublistView(bytes);
}

Widget _app(Widget child) => MaterialApp(
  locale: const Locale('ru'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.defaultBg,
    fontFamily: 'Inter',
  ),
  home: child,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadFonts();
  });

  testWidgets('calendar: month grid with a selected day', (tester) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final cal = CatalogueCalendar.fromJson({
      'month': '2026-11',
      'counts': {'2026-11-30': 3, '2026-11-29': 1},
      'events': [
        {
          'date': '2026-11-30',
          'time': '18:30',
          'kind': 'anime',
          'title': 'Судьба/Девочка-волшебница Иллия 2',
          'label': 'Серия 9',
          'cover': null,
          'anilist_id': 1,
          'src': 'airing',
        },
        {
          'date': '2026-11-30',
          'time': null,
          'kind': 'manga',
          'title': 'Синий экзорцист',
          'label': 'Глава 152',
          'cover': null,
          'anilist_id': 2,
          'src': 'chapter',
        },
        {
          'date': '2026-11-30',
          'time': null,
          'kind': 'movie',
          'title': 'Железный человек',
          'label': 'Премьера',
          'cover': null,
          'tmdb_id': 1726,
          'src': 'premiere',
        },
      ],
    });

    await tester.pumpWidget(
      _app(
        CalendarScreen(
          initialMonth: DateTime(2026, 11, 30),
          remote: _FakeRemote(month: cal, deck: const []),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Серия 9'), findsNothing);
    expect(find.textContaining('Глава 152'), findsOneWidget);
    await expectLater(
      find.byType(CalendarScreen),
      matchesGoldenFile('goldens/calendar.png'),
    );
  });

  testWidgets('cards: poster, name, description and genres', (tester) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final deck = [
      _card(
        id: 'al:1',
        title: 'Семь главенствующих мечей',
        description:
            'В магической академии «Кимберли» начался новый учебный год. '
            'Полные энтузиазма ученики прибывают на церемонию поступления, '
            'где их ждёт встреча с семью сильнейшими магами.',
        genres: const ['Экшен', 'Фэнтези', 'Школа'],
        cover: 'https://example.invalid/cover.jpg',
        format: 'Сериал',
        year: 2023,
        score: 8.1,
      ),
    ];

    await tester.pumpWidget(
      _app(
        CardsScreen(
          remote: _FakeRemote(month: CatalogueCalendar.empty, deck: deck),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Семь главенствующих мечей'), findsOneWidget);
    await expectLater(
      find.byType(CardsScreen),
      matchesGoldenFile('goldens/cards.png'),
    );
    // The 3 s cut timer must not outlive the test.
    await tester.pump(const Duration(seconds: 4));
  });
}
