import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/models/person.dart';
import 'package:watch_app/core/zmode/remote_catalogue.dart';
import 'package:watch_app/core/zmode/zmode_ids.dart';

void main() {
  /// The server's `cast` block on a film card (TMDB credits, billing order).
  Map<String, dynamic> film() => {
    'id': 7843,
    'tmdb_id': 1726,
    'imdb_id': 'tt0371746',
    'media_type': 'movie',
    'title': 'Железный человек',
    'title_original': 'Iron Man',
    'year': 2008,
    'description': 'Миллиардер строит броню.',
    'characters': <Object>[],
    'cast': [
      {
        'id': 3223,
        'tmdb_person_id': 3223,
        'name': 'Роберт Дауни мл.',
        'character': 'Тони Старк',
        'role': 'Тони Старк',
        'image': 'https://image.tmdb.org/t/p/w185/rdj.jpg',
        'order': 0,
        'department': 'Актёр',
        'person': {'source': 'tmdb', 'id': 3223},
      },
      {
        'id': 18288,
        'tmdb_person_id': 18288,
        'name': 'Терренс Ховард',
        'character': 'Роуди',
        'role': 'Роуди',
        'image': null,
        'order': 1,
        'department': 'Актёр',
        'person': {'source': 'tmdb', 'id': 18288},
      },
    ],
  };

  test('a film card fills the Cast tab from the server cast, in billing order',
      () {
    final d = RemoteCatalogue().detail(
      film(),
      url: 'zm://movie/tmdb:1726',
      kind: ZKind.movie,
    );

    expect(d.castMembers.map((c) => c.name),
        ['Роберт Дауни мл.', 'Терренс Ховард']);
    expect(d.castMembers.first.role, 'Тони Старк');
    expect(d.castMembers.first.photo, contains('rdj.jpg'));
    final person = d.castMembers.first.person!;
    expect(person.source, PersonSource.tmdb);
    expect(person.id, 3223);
    expect(person.photo, contains('rdj.jpg'));
    // A credit without a picture still opens its person page.
    expect(d.castMembers.last.person!.id, 18288);
  });

  test('an anime card keeps its characters, not the film cast', () {
    final j = {
      'id': 3269,
      'anilist_id': 140960,
      'media_type': 'anime',
      'title': 'Аниме',
      'characters': [
        {'id': 1, 'anilist_id': 11, 'name': 'Герой', 'image': null, 'role': 'MAIN'},
      ],
    };
    final d = RemoteCatalogue().detail(j, url: 'zm://anime/al:140960');
    expect(d.castMembers.single.name, 'Герой');
    expect(d.castMembers.single.person!.source, PersonSource.anilistCharacter);
  });
}
