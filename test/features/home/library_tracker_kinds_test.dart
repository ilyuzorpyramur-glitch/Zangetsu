import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/mode/content_mode.dart';
import 'package:watch_app/core/tracker/mangabaka_service.dart';
import 'package:watch_app/core/tracker/tracker.dart';
import 'package:watch_app/features/home/library_filter.dart';

class _Tracker implements Tracker {
  _Tracker({this.supportsReading = true});
  @override
  final bool supportsReading;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MangaBaka extends _Tracker implements MangaBakaService {}

void main() {
  test('My List keeps all three groups', () {
    expect(libraryGroupsForTracker(null), ContentGroup.values);
  });
  test('MangaBaka hides streaming and opens on manga', () {
    final tracker = _MangaBaka();
    expect(libraryGroupsForTracker(tracker), [
      ContentGroup.mangaComics,
      ContentGroup.novelsBooks,
    ]);
    expect(
      libraryGroupForTracker(tracker, ContentMode.anime),
      ContentGroup.mangaComics,
    );
    expect(
      libraryKindForTracker(tracker, ContentMode.anime),
      ContentMode.manga,
    );
    expect(
      libraryKindForTracker(tracker, ContentMode.novel),
      ContentMode.novel,
    );
  });
  test('video-only trackers hide the reading groups', () {
    final tracker = _Tracker(supportsReading: false);
    expect(libraryGroupsForTracker(tracker), [ContentGroup.moviesTv]);
    expect(
      libraryGroupForTracker(tracker, ContentMode.manga),
      ContentGroup.moviesTv,
    );
    expect(
      libraryKindForTracker(tracker, ContentMode.manga),
      ContentMode.anime,
    );
  });
  test('mixed trackers keep every group and the selected one', () {
    final tracker = _Tracker();
    expect(libraryGroupsForTracker(tracker), ContentGroup.values);
    for (final mode in ContentMode.values) {
      expect(
        libraryGroupForTracker(tracker, mode),
        contentGroupOf(mode),
      );
    }
  });
}
