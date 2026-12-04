import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/zmode/adult_catalogue.dart';
import 'package:watch_app/core/zmode/zmode_ids.dart';

class _Adapter implements HttpClientAdapter {
  final requests = <Uri>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, _, _) async {
    requests.add(options.uri);
    if (options.uri.path == '/api/v2/video/search/') {
      return _json({
        'count': 2,
        'videos': [
          {
            'id': 'abc123',
            'title': 'Hentai Test &amp; Friends',
            'keywords': 'animation, anime hentai, animation',
            'rate': '4.50',
            'length_sec': 375,
            'default_thumb': {'src': 'https://cdn.example/thumb.jpg'},
          },
          {
            'id': 'def456',
            'title': 'Another Clip',
            'keywords': 'tag one, tag two',
            'rate': '3.10',
            'length_sec': 61,
            'default_thumb': {'src': 'https://cdn.example/thumb2.jpg'},
          },
        ],
      });
    }
    if (options.uri.path == '/api/v2/video/id/') {
      return _json({
        'id': 'abc123',
        'title': 'Hentai Test &amp; Friends',
        'keywords': 'animation, anime hentai',
        'rate': '4.50',
        'length_sec': 375,
        'default_thumb': {'src': 'https://cdn.example/thumb.jpg'},
      });
    }
    throw UnsupportedError('unexpected ${options.uri}');
  }

  ResponseBody _json(Map<String, dynamic> body) => ResponseBody.fromString(
    jsonEncode(body),
    200,
    headers: {
      'content-type': ['application/json'],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  late AdultCatalogue catalogue;
  late _Adapter adapter;

  setUp(() {
    adapter = _Adapter();
    catalogue = AdultCatalogue(Dio()..httpClientAdapter = adapter);
  });

  test('porn home rows use Eporner and carry playable canonical ids', () async {
    final rows = await catalogue.home(ZKind.porn);
    expect(rows, isNotEmpty);
    expect(rows.first.items, isNotEmpty);
    final item = rows.first.items.first;
    expect(item.title, 'Hentai Test & Friends');
    expect(item.cover, 'https://cdn.example/thumb.jpg');
    expect(item.url, 'zm://porn/ep:abc123');
    expect(item.isAdult, isTrue);
    expect(item.genres, ['animation', 'anime hentai']);
    // The row must be pageable through the same query it came from.
    expect(rows.first.more?.kind, 'zm_adult');
    expect(rows.first.more?.categoryId, 'p:top');
  });

  test(
    'detail returns one Eporner episode the detail screen opens as video',
    () async {
      final d = await catalogue.detail(
        const ZCanonical(ZKind.porn, 'ep:abc123'),
      );
      expect(d.title, 'Hentai Test & Friends');
      expect(d.episodes, hasLength(1));
      expect(d.episodes.first.url, 'eporner://video/abc123');
      expect(d.durationMins, 7);
    },
  );

  test('search hits the Eporner search endpoint', () async {
    final items = await catalogue.search('hentai', ZKind.hentaiVideo);
    expect(items, hasLength(2));
    expect(adapter.requests.single.queryParameters['query'], 'hentai');
  });
}
