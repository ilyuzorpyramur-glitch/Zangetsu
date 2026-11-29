import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/models/episode.dart';
import 'package:watch_app/core/models/episode_title.dart';

void main() {
  group('carryEpisodeDisplayMeta', () {
    // Detail paints catalogue/AniZip titles, then the matched source's
    // "Episode N" list lands. Display must stay on the metadata stack.
    test('keeps AniZip names when the source only has Episode N', () {
      final previous = [
        const Episode(
          id: '1',
          title: 'Episode 1',
          number: 1,
          url: 'zm://a/ep/1',
          metaTitle: 'Homecoming',
          description: 'Naruto returns.',
        ),
      ];
      final next = [
        const Episode(
          id: '1',
          title: 'Episode 1',
          number: 1,
          url: 'zm://a/ep/1',
        ),
      ];
      final out = carryEpisodeDisplayMeta(previous, next);
      expect(out.single.metaTitle, 'Homecoming');
      expect(out.single.description, 'Naruto returns.');
    });

    test('does not overwrite a real source title with a generic catalogue one',
        () {
      final previous = [
        const Episode(
          id: '1',
          title: 'Episode 1',
          number: 1,
          url: 'zm://a/ep/1',
        ),
      ];
      final next = [
        const Episode(
          id: '1',
          title: 'The Bridge to Peace',
          number: 1,
          url: 'zm://a/ep/1',
        ),
      ];
      final out = carryEpisodeDisplayMeta(previous, next);
      expect(out.single.title, 'The Bridge to Peace');
    });
  });

  group('episodeDisplayTitle', () {
    // Kodik numbers its list "Серия N"; the real name comes from the
    // catalogue. Before the RU markers were stripped, "Серия 1" won and the
    // user saw nothing but numbers.
    test('ignores a Kodik-style "Серия N" and shows the catalogue name', () {
      const ep = Episode(
        id: '1',
        title: 'Серия 1',
        number: 1,
        url: 'zm://a/ep/1',
        metaTitle: 'Последний шанс на медленный танец',
      );
      expect(
        episodeDisplayTitle(ep),
        'Последний шанс на медленный танец',
      );
    });

    test('falls back to null when only "Серия N" is known', () {
      const ep = Episode(
        id: '3',
        title: 'Серия 3',
        number: 3,
        url: 'zm://a/ep/3',
      );
      expect(episodeDisplayTitle(ep), isNull);
      expect(isGenericEpisodeTitle(ep.title, 3), isTrue);
    });

    test('keeps a real name that follows a Russian marker', () {
      const ep = Episode(
        id: '4',
        title: 'Серия 4 — Кто-то, кого я знал',
        number: 4,
        url: 'zm://a/ep/4',
        metaTitle: 'Кто-то, кого я знал',
      );
      expect(episodeDisplayTitle(ep), 'Кто-то, кого я знал');
    });

    test('latin markers still behave', () {
      const ep = Episode(
        id: '5',
        title: 'Episode 5',
        number: 5,
        url: 'zm://a/ep/5',
        metaTitle: 'The Bridge',
      );
      expect(episodeDisplayTitle(ep), 'The Bridge');
    });
  });
}
