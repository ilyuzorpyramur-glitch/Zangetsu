import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/zmode/local_manga_catalogue.dart';
import 'package:watch_app/core/zmode/zmode_ids.dart';

const _uuid = '64ed4d14-9e00-4b63-8799-547a508f5344';

class _Adapter implements HttpClientAdapter {
  final requests = <Uri>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, _, _) async {
    requests.add(options.uri);
    if (options.uri.path == '/manga') {
      return _json({
        'data': [
          {
            'id': _uuid,
            'type': 'manga',
            'attributes': {
              'title': {'en': 'Rocket Science Love', 'ru': 'Любовь тоже наука'},
              'altTitles': [
                {'en': 'Rocket Science'},
              ],
              'description': {
                'ru': 'Описание по-русски',
                'en': 'English description',
              },
              'year': 2017,
              'status': 'completed',
              'tags': [
                {
                  'attributes': {
                    'name': {'ru': 'Романтика', 'en': 'Romance'},
                  },
                },
                {
                  'attributes': {
                    'name': {'en': 'Comedy'},
                  },
                },
              ],
            },
            'relationships': [
              {
                'type': 'cover_art',
                'attributes': {'fileName': 'cover-file.png'},
              },
            ],
          },
        ],
      });
    }
    if (options.uri.path == '/manga/$_uuid') {
      return _json({
        'data': {
          'id': _uuid,
          'type': 'manga',
          'attributes': {
            'title': {'ru': 'Любовь тоже наука'},
            'description': {'ru': 'Описание по-русски'},
            'year': 2017,
            'status': 'completed',
            'tags': [
              {
                'attributes': {
                  'name': {'ru': 'Романтика'},
                },
              },
            ],
          },
          'relationships': [
            {
              'type': 'cover_art',
              'attributes': {'fileName': 'cover-file.png'},
            },
          ],
        },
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
  late LocalMangaCatalogue catalogue;
  late _Adapter adapter;

  setUp(() {
    adapter = _Adapter();
    catalogue = LocalMangaCatalogue(Dio()..httpClientAdapter = adapter);
  });

  test(
    'hentai shelf asks MangaDex for pornographic titles in Russian first',
    () async {
      final rows = await catalogue.home(ZKind.hentai);
      expect(rows, isNotEmpty);
      final item = rows.first.items.first;
      expect(item.title, 'Любовь тоже наука');
      expect(item.englishTitle, 'Rocket Science');
      expect(item.url, 'zm://hentai/md:$_uuid');
      expect(
        item.cover,
        'https://uploads.mangadex.org/covers/$_uuid/cover-file.png.512.jpg',
      );
      expect(item.isAdult, isTrue);
      final uri = adapter.requests.first;
      expect(uri.query, contains('contentRating%5B%5D=erotica'));
      expect(uri.query, contains('contentRating%5B%5D=pornographic'));
      expect(uri.query, contains('availableTranslatedLanguage%5B%5D=ru'));
      expect(uri.query, contains('availableTranslatedLanguage%5B%5D=en'));
    },
  );

  test('comics shelf excludes adult ratings', () async {
    await catalogue.home(ZKind.comics);
    final uri = adapter.requests.first;
    expect(uri.query, contains('contentRating%5B%5D=safe'));
    expect(uri.query, contains('contentRating%5B%5D=suggestive'));
    expect(uri.query, isNot(contains('pornographic')));
  });

  test(
    'detail carries title, description and cover from the same gallery',
    () async {
      final d = await catalogue.detail(
        const ZCanonical(ZKind.hentai, 'md:$_uuid'),
      );
      expect(d.title, 'Любовь тоже наука');
      expect(d.description, 'Описание по-русски');
      expect(d.year, '2017');
      expect(d.genres, ['Романтика']);
      expect(d.sourceId, 'mangadex');
      expect(d.isAdult, isTrue);
    },
  );
}
