import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/theme/app_colors.dart';
import 'package:watch_app/core/zmode/news_item.dart';
import 'package:watch_app/core/zmode/remote_catalogue.dart';
import 'package:watch_app/features/news/news_screen.dart';
import 'package:watch_app/l10n/app_localizations.dart';

/// Preview harness for the «Новости» tab: the feed with pictures and one story
/// with its body (paragraphs plus the portraits of the people it is about),
/// written as PNGs so the layout can be looked at without a phone.
///
/// Run: `flutter test --update-goldens test/news_preview_test.dart`
/// The PNGs land in `test/goldens/`.
class _FakeRemote extends RemoteCatalogue {
  _FakeRemote(this.items);

  final List<NewsItem> items;

  @override
  Future<List<NewsItem>> news({
    int limit = 40,
    int offset = 0,
    String kind = 'all',
  }) async => items;

  @override
  Future<NewsItem> newsDetail(int id) async =>
      items.firstWhere((n) => n.id == id, orElse: () => items.first);
}

NewsItem _item({
  required int id,
  required String title,
  String? image,
  String category = 'Аниме',
  String? source,
  String? summary,
  bool hasBody = false,
  List<NewsBlock> body = const [],
}) => NewsItem(
  id: id,
  title: title,
  url: 'https://www.animenewsnetwork.com/news/1',
  image: image,
  category: category,
  source: source,
  summary: summary,
  publishedAt: DateTime.now().subtract(const Duration(hours: 5)),
  hasBody: hasBody,
  body: body,
  translated: true,
);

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
  home: child,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // CachedNetworkImage asks the platform for a cache directory; in a widget
    // test there is no plugin, so point it at the system temp dir. Pictures
    // themselves cannot load here (the harness answers HTTP 400) — the golden
    // checks the layout: where a picture sits and what its caption says.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.path,
    );
    await _loadFonts();
  });

  testWidgets('news: feed with pictures and a row without one', (tester) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final items = [
      _item(
        id: 1,
        title: 'Netflix будет транслировать 4 аниме-фильма «Евангелион» '
            'по всему миру с 18 декабря',
        image: 'https://example.invalid/eva.jpg',
      ),
      _item(
        id: 2,
        title: 'Пятое аниме Gegege no Kitarō получит новое короткометражное '
            'продолжение следующей осенью',
        image: 'https://example.invalid/kira.jpg',
      ),
      _item(
        id: 3,
        title: 'Манга Wandance уходит на перерыв',
        category: 'Манга',
      ),
      _item(
        id: 4,
        title: 'Фую Юкимия выпускает мангу «Девушка встречает тортбоя»',
        category: 'Манга',
        image: 'https://example.invalid/cake.jpg',
      ),
    ];

    await tester.pumpWidget(_app(NewsScreen(remote: _FakeRemote(items))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Netflix будет'), findsOneWidget);
    await expectLater(
      find.byType(NewsScreen),
      matchesGoldenFile('goldens/news_feed.png'),
    );
  });

  testWidgets('news: a story about two people keeps their pictures',
      (tester) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const lead =
        'Певица LiSA и актёр озвучивания Тацухиса Судзуки объявили в субботу, '
        'что развелись.';
    final article = _item(
      id: 88,
      title: 'Певица LiSA и актёр озвучивания Тацухиса Судзуки объявляют о разводе',
      image: 'https://example.invalid/divorce.jpg',
      category: 'Люди',
      hasBody: true,
      body: const [
        NewsBlock.paragraph('2 артиста сделали объявление отдельно', lead: true),
        NewsBlock.image('https://example.invalid/lisa.jpg', caption: '©LiSA'),
        NewsBlock.image('https://example.invalid/suzuki.jpg',
            caption: '©鈴木達央'),
        NewsBlock.paragraph(lead),
        NewsBlock.paragraph(
            'LiSA и Судзуки объявили о своём браке в январе 2020 года. '
            'В апреле 2023 года LiSA сообщила, что родила ребёнка.'),
      ],
    );

    await tester.pumpWidget(
      _app(
        NewsArticleScreen(
          item: article,
          remote: _FakeRemote([article]),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('2 артиста сделали объявление отдельно'), findsOneWidget);
    expect(find.textContaining('LiSA и актёр озвучивания'), findsOneWidget);
    // The link out to ANN is gone: the story is read here.
    expect(find.textContaining('Открыть на ANN'), findsNothing);
    await expectLater(
      find.byType(NewsArticleScreen),
      matchesGoldenFile('goldens/news_article.png'),
    );
  });

  testWidgets('film news: Variety feed and a story with its pictures',
      (tester) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final items = [
      _item(
        id: 1000001,
        title: 'В антиутопии «Азул» мальчик и его собака-робот ищут отца '
            'в окровавленной картелем Мексике',
        image: 'https://example.invalid/azul.jpg',
        category: 'Материалы',
        source: 'Variety',
      ),
      _item(
        id: 1000004,
        title: 'Райан Джонсон говорит, что кинотеатры — его «приоритет»',
        image: 'https://example.invalid/rian.jpg',
        category: 'Новости',
        source: 'Variety',
      ),
      _item(
        id: 1000003,
        title: 'Японский фильм ужасов «В коробке» выиграл конкурс '
            'ATF x EST N8 в Сингапуре',
        category: 'Рынок',
        source: 'Variety',
      ),
    ];

    await tester.pumpWidget(_app(NewsScreen(remote: _FakeRemote(items))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('В антиутопии'), findsOneWidget);
    await expectLater(
      find.byType(NewsScreen),
      matchesGoldenFile('goldens/film_news_feed.png'),
    );
  });

  testWidgets('film news: the article names Variety as its source',
      (tester) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final article = _item(
      id: 1000001,
      title: 'В антиутопии «Азул» мальчик и его собака-робот ищут отца '
          'в окровавленной картелем Мексике',
      image: 'https://example.invalid/azul.jpg',
      category: 'Материалы',
      source: 'Variety',
      hasBody: true,
      body: const [
        NewsBlock.paragraph(
            'У Алгоритмо Мальвадо было видение: он не сможет сбежать.',
            lead: true),
        NewsBlock.image('https://example.invalid/azul1.jpg',
            caption: '«Азул»'),
        NewsBlock.paragraph(
            'Результатом стал «Азул» («Синий»), короткометражный фильм, '
            'получивший в октябре премию Ариэль.'),
      ],
    );

    await tester.pumpWidget(
      _app(NewsArticleScreen(item: article, remote: _FakeRemote([article]))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Variety'), findsOneWidget);
    await expectLater(
      find.byType(NewsArticleScreen),
      matchesGoldenFile('goldens/film_news_article.png'),
    );
  });
}
