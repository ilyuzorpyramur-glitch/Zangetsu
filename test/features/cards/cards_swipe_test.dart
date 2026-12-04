import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/models/media_item.dart';
import 'package:watch_app/core/models/provider_info.dart';
import 'package:watch_app/core/theme/app_colors.dart';
import 'package:watch_app/core/zmode/catalogue_card.dart';
import 'package:watch_app/core/zmode/remote_catalogue.dart';
import 'package:watch_app/features/cards/cards_screen.dart';
import 'package:watch_app/l10n/app_localizations.dart';

class _FakeRemote extends RemoteCatalogue {
  _FakeRemote(this.deck);

  final List<CatalogueCard> deck;

  @override
  Future<List<CatalogueCard>> cards({int limit = 20, int? seed}) async => deck;

  @override
  Future<CatalogueCalendar> calendar(String month) async =>
      CatalogueCalendar.empty;
}

CatalogueCard _card(String id, String title) => CatalogueCard(
  item: MediaItem(
    id: id,
    title: title,
    cover: null,
    url: 'zm://anime/$id',
    type: ProviderType.anime,
    sourceId: 'zmode',
    genres: const ['Экшен'],
  ),
  description: 'Описание тайтла, достаточно длинное для карточки.',
  format: 'Сериал',
  year: 2024,
  score: 8.0,
);

Widget _app(Widget child) => MaterialApp(
  locale: const Locale('ru'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.defaultBg,
  ),
  home: child,
);

void main() {
  testWidgets('a swipe left advances to the next card without throwing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final deck = [
      _card('al:1', 'Первая карточка'),
      _card('al:2', 'Вторая карточка'),
      _card('al:3', 'Третья карточка'),
    ];
    await tester.pumpWidget(_app(CardsScreen(remote: _FakeRemote(deck))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Первая карточка'), findsOneWidget);

    // The old build started a media_kit trailer on every card and tore it
    // down mid-swipe; a drag over the card was enough to take the app down.
    await tester.drag(find.text('Первая карточка'), const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Вторая карточка'), findsOneWidget);
  });

  testWidgets('a short drag springs the card back instead of skipping it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final deck = [
      _card('al:1', 'Первая карточка'),
      _card('al:2', 'Вторая карточка'),
    ];
    await tester.pumpWidget(_app(CardsScreen(remote: _FakeRemote(deck))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.drag(find.text('Первая карточка'), const Offset(-40, 0));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Первая карточка'), findsOneWidget);
  });
}
