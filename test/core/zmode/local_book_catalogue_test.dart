import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/models/media_detail.dart';
import 'package:watch_app/core/models/provider_info.dart';
import 'package:watch_app/core/zmode/local_book_catalogue.dart';
import 'package:watch_app/core/zmode/zmode_ids.dart';

/// Answers every GET from a path → body map, so the catalogue's own parsing
/// is what the test exercises (no network, no fixtures on disk).
class _FeedAdapter implements HttpClientAdapter {
  _FeedAdapter(this.routes);

  final Map<String, String> routes;
  final requested = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, _, _) async {
    final url = o.uri.toString();
    requested.add(url);
    for (final entry in routes.entries) {
      if (url.contains(entry.key)) {
        return ResponseBody.fromString(
          entry.value,
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html; charset=utf-8'],
          },
        );
      }
    }
    return ResponseBody.fromString('not found', 404);
  }

  @override
  void close({bool force = false}) {}
}

const _newFeed = '''
<feed xmlns="http://www.w3.org/2005/Atom">
 <title>Новинки</title>
 <entry>
  <title>Сын по обещанию</title>
  <author><name>Воронова Катерина</name><uri>/a/344862</uri></author>
  <link href="/i/40/898540/cover.jpg" rel="http://opds-spec.org/image" type="image/jpeg" />
  <category term="Современные любовные романы" label="Современные любовные романы" />
  <link href="/b/898540/fb2/opds" rel="http://opds-spec.org/acquisition/open-access" type="application/fb2+zip" />
 </entry>
 <entry>
  <title>Без обложки</title>
  <link href="/b/898541/fb2/opds" rel="http://opds-spec.org/acquisition/open-access" type="application/fb2+zip" />
 </entry>
</feed>
''';

const _genresFeed = '''
<feed xmlns="http://www.w3.org/2005/Atom">
 <entry>
  <title>Азиатское фэнтези</title>
  <content type="text">5 новых книг</content>
  <link href="/opds/new/0/newgenres/268" type="application/atom+xml;profile=opds-catalog" />
 </entry>
</feed>
''';

const _bookPage = '''
<html><body>
<h1 class="title">Толкиен (djvu)</h1>
<script>var bookId = 176437</script>
<a href="/a/57092">Анастасия Евгеньевна Жаркова</a> &nbsp;
<div class="g-nonf_biography"><p class="genre"><a href="/g/89" class="genre">Биографии и мемуары: прочее</a></p>
<div class="g-hum">издано в серии <a href="/s/12618">100 человек, изменивших ход истории</a></div>
<img src="/ib/80/62880/cover_57.jpg" alt="Cover image" title="Cover image" />
<h2>Аннотация</h2>
<p>Во второй половине XIX века в Англии появилось несколько шедевров детской литературы.</p>
<p>В этом ряду особое место занимают повесть «Хоббит» и трилогия «Властелин Колец».</p>
<hr/>
<a href="/b/176437/read">(читать)</a>
<div class="comment"><a href="/a/999">Чужой автор из комментариев</a></div>
</body></html>
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FeedAdapter adapter;
  late LocalBookCatalogue catalogue;

  setUp(() {
    adapter = _FeedAdapter({
      '/opds/new/1/new': _newFeed,
      '/opds/new/0/new': _newFeed,
      '/opds/newgenres': _genresFeed,
      '/opds/new/0/newgenres/268': _newFeed,
      '/opds/search': _newFeed,
      '/b/176437': _bookPage,
    });
    final dio = Dio(BaseOptions(baseUrl: LocalBookCatalogue.base))
      ..httpClientAdapter = adapter;
    catalogue = LocalBookCatalogue(dio);
  });

  test('home builds cover rows from OPDS', () async {
    final rows = await catalogue.home(ZKind.book);
    expect(rows, isNotEmpty);
    expect(rows.first.title, 'Новинки');
    final first = rows.first.items.first;
    expect(first.title, 'Сын по обещанию');
    expect(first.cover, 'https://flibusta.is/i/40/898540/cover.jpg');
    expect(first.url, 'zm://book/fl:898540');
    expect(first.type, ProviderType.novel);
    expect(first.genres, ['Современные любовные романы']);
    // The second book has no cover link and still becomes a card.
    expect(rows.first.items.length, 2);
    expect(rows.first.items[1].cover, isNull);
    // The genre row is fetched from its own feed.
    expect(rows.map((r) => r.title), contains('Азиатское фэнтези'));
  });

  test('search sends the query and parses the feed', () async {
    final items = await catalogue.search('толкиен', ZKind.book);
    expect(items, hasLength(2));
    expect(
      adapter.requested.last,
      contains('searchTerm=${Uri.encodeQueryComponent('толкиен')}'),
    );
  });

  test('browseRow pages the new feed', () async {
    final items = await catalogue.browseRow('new', 2);
    expect(items, hasLength(2));
    expect(adapter.requested.last, contains('/opds/new/1/new'));
  });

  test('detail reads the book page', () async {
    final d = await catalogue.detail(
      const ZCanonical(ZKind.book, 'fl:176437'),
    );
    expect(d.title, 'Толкиен');
    expect(d.authors, ['Анастасия Евгеньевна Жаркова']);
    expect(d.authors, isNot(contains('Чужой автор из комментариев')));
    expect(d.cover, 'https://flibusta.is/ib/80/62880/cover_57.jpg');
    expect(d.genres, ['Биографии и мемуары: прочее']);
    // The series line stays on Flibusta: the card has no «Серия» row and
    // «Создатели» would mislabel it, so it is not carried into the card.
    expect(d.studios, isEmpty);
    expect(d.description, contains('шедевров детской литературы'));
    expect(d.description, contains('«Хоббит»'));
    expect(d.sourceId, 'flibusta');
    expect(d.status, MediaStatus.unknown);
  });

  test('detail rejects a non-Flibusta id', () async {
    expect(
      () => catalogue.detail(const ZCanonical(ZKind.book, 'fl:abc')),
      throwsArgumentError,
    );
  });
}
