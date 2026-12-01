import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/metadata/people_service.dart';
import 'package:watch_app/core/models/person.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);
  final Object? Function(Uri uri) respond;

  @override
  Future<ResponseBody> fetch(RequestOptions o, _, _) async {
    return ResponseBody.fromString(
      jsonEncode(respond(o.uri)),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  PeopleService build(Object? Function(Uri uri) respond) =>
      PeopleService(dio: Dio()..httpClientAdapter = _Adapter(respond));

  const payload = {
    'tmdb_id': 17419,
    'name': 'Брайан Крэнстон',
    'name_original': 'Bryan Cranston',
    'image': 'https://image.tmdb.org/t/p/w300/p.jpg',
    'description': 'Американский актёр.',
    'role': 'Актёр',
    'traits': [
      {'label': 'Дата рождения', 'value': '7 марта 1956 (70 г.)'},
      {'label': 'Рост', 'value': '179 см'},
    ],
    'socials': [
      {
        'label': 'IMDb',
        'url': 'https://www.imdb.com/name/nm0186505/',
        'kind': 'imdb',
      },
      {'label': 'Instagram', 'url': 'https://www.instagram.com/bryancranston/', 'kind': 'instagram'},
    ],
    'awards': [
      {'title': 'Премия «Эмми»', 'event': 'Награда', 'year': 2014, 'kind': 'lead'},
      {'title': 'Премия «Золотой глобус»', 'event': 'Номинация', 'year': 2013},
    ],
    'awards_note': null,
    'works': [
      {
        'tmdb_id': 1396,
        'media_type': 'tv',
        'title': 'Во все тяжкие',
        'year': '2008',
        'role': 'Уолтер Уайт',
        'cover': 'https://image.tmdb.org/t/p/w342/t.jpg',
      },
      {
        'tmdb_id': 11660,
        'media_type': 'movie',
        'title': 'Драйв',
        'year': '2011',
        'role': null,
      },
    ],
    'works_total': 236,
  };

  Future<PersonProfile?> load(Map<String, Object?> body) => build(
    (uri) => body,
  ).load(const PersonRef(id: 17419, source: PersonSource.tmdb, name: 'X'));

  test('a film actor comes from the catalogue page, not from TMDB', () async {
    final p = await load(payload);

    expect(p!.name, 'Брайан Крэнстон');
    expect(p.nativeName, 'Bryan Cranston');
    expect(p.subtitle, 'Актёр');
    expect(p.traits.map((t) => t.label), ['Дата рождения', 'Рост']);
    expect(p.socials.map((s) => s.label), ['IMDb', 'Instagram']);
  });

  test('filmography carries the year and the role, and its TMDb identity',
      () async {
    final p = await load(payload);

    final byTitle = {for (final w in p!.works) w.title: w};
    expect(byTitle['Во все тяжкие']!.subtitle, '2008 · Уолтер Уайт');
    expect(byTitle['Во все тяжкие']!.tmdbId, 1396);
    expect(byTitle['Во все тяжкие']!.tmdbIsTv, isTrue);
    // A credit with no character keeps the year alone.
    expect(byTitle['Драйв']!.subtitle, '2011');
    expect(byTitle['Драйв']!.tmdbIsTv, isFalse);
    // A film has no chapters to read.
    expect(byTitle['Драйв']!.isReading, isFalse);
  });

  test('awards and the honest "none in the base" note both reach the page',
      () async {
    final p = await load(payload);
    expect(p!.awards.map((a) => a.title),
        ['Премия «Эмми»', 'Премия «Золотой глобус»']);
    expect(p.awards.first.year, 2014);
    expect(p.awardsNote, isNull);

    final empty = await load({
      ...payload,
      'awards': <Object>[],
      'awards_note': 'Наград и номинаций в открытой базе (Wikidata) нет',
    });
    expect(empty!.awards, isEmpty);
    expect(empty.awardsNote, contains('Wikidata'));
  });
}
