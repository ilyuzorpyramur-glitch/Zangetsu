import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/mode/content_mode.dart';
import 'package:watch_app/core/models/provider_info.dart';

void main() {
  test('every section belongs to exactly one of the three groups', () {
    final seen = <ContentMode, ContentGroup>{};
    for (final mode in ContentMode.values) {
      final group = contentGroupOf(mode);
      expect(seen.containsKey(mode), isFalse, reason: '$mode mapped twice');
      seen[mode] = group;
    }
    expect(seen.length, ContentMode.values.length);
    // The owner's three groups, each with real sections behind it.
    expect(ContentGroup.values.length, 3);
    for (final group in ContentGroup.values) {
      expect(
        ContentMode.values.where((m) => contentGroupOf(m) == group),
        isNotEmpty,
      );
    }
  });

  test('a group covers the same provider types as the section it opens on', () {
    for (final group in ContentGroup.values) {
      for (final type in ProviderType.values) {
        expect(
          group.matchesProvider(type),
          group.defaultMode.matchesProvider(type),
          reason: '$group / $type',
        );
      }
    }
  });

  test('NSFW sections live in their content groups, never alone', () {
    expect(contentGroupOf(ContentMode.hentaiVideo), ContentGroup.moviesTv);
    expect(contentGroupOf(ContentMode.porn), ContentGroup.moviesTv);
    expect(contentGroupOf(ContentMode.hentai), ContentGroup.mangaComics);
    expect(contentGroupOf(ContentMode.pornComics), ContentGroup.mangaComics);
  });

  test('saved titles of every section land in a group by type', () {
    // Mirrors how My List filters: every provider type an entry can carry is
    // matched by one of the three groups, so nothing saved falls through.
    for (final type in ProviderType.values) {
      final matching = ContentGroup.values
          .where((g) => g.matchesProvider(type))
          .toList();
      expect(matching, hasLength(1), reason: '$type');
    }
  });
}
