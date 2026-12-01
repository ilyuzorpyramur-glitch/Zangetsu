import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/di/injector.dart';
import 'package:watch_app/core/metadata/people_service.dart';
import 'package:watch_app/core/models/person.dart';
import 'package:watch_app/core/theme/app_colors.dart';
import 'package:watch_app/features/people/person_page.dart';

/// Preview harness for a seiyuu page's award badges: a picture per award with
/// its caption underneath (name, ceremony, year). Written as a PNG so the
/// layout can be looked at without a phone.
///
/// Run: `flutter test --update-goldens test/people_awards_preview_test.dart`
/// The PNG lands in `test/goldens/people_awards.png`.
Future<void> _loadFonts() async {
  final loader = FontLoader('Inter')..addFont(_font('assets/fonts/Inter.ttf'));
  await loader.load();
}

Future<ByteData> _font(String path) async =>
    ByteData.sublistView(await File(path).readAsBytes());

Widget _app(Widget child) => MaterialApp(
  theme: ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.defaultBg,
    fontFamily: 'Inter',
  ),
  home: Scaffold(
    backgroundColor: AppColors.defaultBg,
    body: SafeArea(child: child),
  ),
);

/// A stand-in for the network-backed service: the page under test is the real
/// one, only its data is canned.
class _FakePeople extends PeopleService {
  _FakePeople(this.profile);

  final PersonProfile profile;

  @override
  Future<PersonProfile?> load(PersonRef ref) async => profile;
}

/// Four badges, one per category the server parses.
const _awards = [
  PersonAward(
    title: 'Лучший новый актёр',
    event: '5-я ежегодная премия Сэйю',
    year: 2011,
    kind: 'newcomer',
  ),
  PersonAward(
    title: 'Лучший актёр второго плана',
    event: '13-я ежегодная премия Сэйю',
    year: 2019,
    kind: 'supporting',
  ),
  PersonAward(
    title: 'Лучший актёр главной роли',
    event: '9-я премия Сэйю',
    year: 2015,
    kind: 'lead',
  ),
  PersonAward(
    title: 'Лучшая песня',
    event: '6-я премия Сэйю',
    year: 2012,
    kind: 'music',
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // CachedNetworkImage asks the platform for a cache directory; a widget
    // test has no plugins, so point it at the system temp dir. The photos
    // themselves cannot load here — the golden checks the layout.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.path,
    );
    await _loadFonts();
  });

  test('an award kind picks its badge picture', () {
    expect(personAwardBadge('lead'), 'trophy');
    expect(personAwardBadge('newcomer'), 'star');
    expect(personAwardBadge('supporting'), 'medal');
    expect(personAwardBadge('music'), 'mic');
    expect(personAwardBadge('world'), 'globe');
    // Anything the server does not classify still gets a rosette.
    expect(personAwardBadge(null), 'award');
  });

  testWidgets('awards: a badge picture with the caption under it',
      (tester) async {
    tester.view.physicalSize = const Size(411, 520);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);


    // Pictures decode asynchronously: without a real async gap the badges
    // stay empty circles in the golden.
    await tester.runAsync(() async {
      await tester.pumpWidget(_app(const PersonAwardsBlock(awards: _awards)));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    // The badge files must actually be in the bundle: a missing asset is a
    // blank square in the golden.
    for (final name in const [
      'trophy',
      'star',
      'medal',
      'mic',
      'globe',
      'award',
    ]) {
      final bytes =
          await rootBundle.load('assets/icons/awards/$name.png');
      expect(bytes.lengthInBytes, greaterThan(500), reason: '$name.png');
    }

    expect(find.text('Лучший новый актёр'), findsOneWidget);
    expect(find.textContaining('5-я ежегодная премия Сэйю'), findsOneWidget);
    await expectLater(
      find.byType(PersonAwardsBlock),
      matchesGoldenFile('goldens/people_awards.png'),
    );
  });

  testWidgets('a seiyuu page: facts, then the awards as badges', (tester) async {
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    addTearDown(() => sl.reset());

    sl.registerSingleton<PeopleService>(
      _FakePeople(
        const PersonProfile(
          name: 'Коки Утияма',
          nativeName: '内山昂輝',
          photo: 'https://example.invalid/koki.jpg',
          subtitle: 'Сэйю',
          description:
              'Коки Утияма — японский актёр и сэйю из префектуры Сайтама, '
              'состоящий в театральной труппе Himawari. Роли вне аниме: Лин — '
              'Final Fantasy Type-0, Вентус — Kingdom Hearts.',
          traits: [
            PersonFact(label: 'Дата рождения', value: '16.08.1990'),
            PersonFact(label: 'Возраст', value: '36'),
            PersonFact(label: 'Родной город', value: 'Сайтама'),
            PersonFact(label: 'Начало работы', value: '2003'),
            PersonFact(label: 'Рост', value: '177 см'),
          ],
          socials: [
            PersonSocial(
              label: 'Профиль',
              url: 'https://profile.himawari.net/view/1559',
              kind: 'site',
            ),
          ],
          awards: _awards,
        ),
      ),
    );

    await tester.runAsync(() async {
      await tester.pumpWidget(
        _app(
          const PersonPage(
            person: PersonRef(
              id: 96764,
              source: PersonSource.anilistStaff,
              name: 'Коки Утияма',
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // The row the owner asked for: "Годы работы" is gone, "Начало работы"
    // stays, and the award is a picture with its caption under it.
    expect(find.text('Начало работы'), findsOneWidget);
    expect(find.text('Годы работы'), findsNothing);
    expect(find.text('Награды'), findsOneWidget);
    expect(find.text('Лучший новый актёр'), findsOneWidget);

    await expectLater(
      find.byType(PersonPage),
      matchesGoldenFile('goldens/person_page_seiyuu.png'),
    );
  });
}
