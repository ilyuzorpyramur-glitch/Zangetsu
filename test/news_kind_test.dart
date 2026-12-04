import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/mode/content_mode.dart';
import 'package:watch_app/core/zmode/zmode_prefs.dart';
import 'package:watch_app/features/news/news_screen.dart';

/// The «Новости» tab follows the Streaming half: anime news in «Аниме»,
/// Variety film news in «Фильмы/ТВ». Series stories carry `tv` and never
/// reach the film feed.
void main() {
  test('streaming halves ask for their own news', () {
    expect(
      newsKindFor(ContentMode.anime, stream: StreamKind.anime),
      'anime',
    );
    expect(
      newsKindFor(ContentMode.anime, stream: StreamKind.movie),
      'movie',
    );
    expect(newsKindLabel(ContentMode.anime, stream: StreamKind.movie),
        contains('Variety'));
  });

  test('other modes keep their own feeds', () {
    expect(newsKindFor(ContentMode.dorama), 'dorama');
    expect(newsKindFor(ContentMode.manga), 'manga');
    expect(newsKindFor(ContentMode.novel), 'novel');
    expect(newsKindFor(null), 'all');
  });
}
