import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/models/provider_info.dart';
import 'package:watch_app/core/zmode/remote_catalogue.dart';
import 'package:watch_app/core/zmode/zmode_ids.dart';

/// The «Фильмы/ТВ» tab browses TMDb's catalogue, where a title is addressed by
/// `tmdb:<id>` and the card's `media_type` says which half it came from —
/// not by the AniList id every anime row carries.
void main() {
  final catalogue = RemoteCatalogue();

  Map<String, dynamic> movie({int id = 872585}) => {
    'id': 42,
    'anilist_id': 0,
    'tmdb_id': id,
    'media_type': 'movie',
    'title': 'Оппенгеймер',
    'title_original': 'Oppenheimer',
    'format': 'Фильм',
    'format_code': 'MOVIE',
    'status_code': 'RELEASED',
    'score': 8.1,
    'genres': ['драма'],
  };

  Map<String, dynamic> series({int id = 1399}) => {
    'id': 43,
    'anilist_id': 0,
    'tmdb_id': id,
    'media_type': 'tv',
    'title': 'Игра Престолов',
    'title_original': 'Game of Thrones',
    'format': 'Сериал',
    'format_code': 'TV',
    'status_code': 'FINISHED',
    'score': 8.4,
    'genres': ['драма'],
  };

  group('item', () {
    test('a film is addressed by its TMDb id', () {
      final item = catalogue.item(movie(), kind: ZKind.movie);
      expect(item.id, 'tmdb:872585');
      expect(item.url, 'zm://movie/tmdb:872585');
      expect(item.type, ProviderType.movie);
      expect(item.anilistId, isNull);
      expect(item.tmdbId, 872585);
      expect(item.tmdbIsTv, isFalse);
      expect(item.score, 81);
    });

    test('a series on the mixed tab keeps its own kind and url', () {
      // The tab browses `movie_tv`, so the card's media_type is the only
      // thing that knows this row is a series.
      final item = catalogue.item(series(), kind: ZKind.movie);
      expect(item.url, 'zm://tv/tmdb:1399');
      expect(item.tmdbIsTv, isTrue);
      expect(item.type, ProviderType.movie);
    });

    test('an anime row keeps the AniList identity it always had', () {
      final item = catalogue.item({
        'anilist_id': 16498,
        'tmdb_id': null,
        'media_type': 'anime',
        'title': 'Атака титанов',
        'format_code': 'TV',
        'status_code': 'FINISHED',
      });
      expect(item.id, 'al:16498');
      expect(item.url, 'zm://anime/al:16498');
      expect(item.tmdbId, isNull);
    });
  });

  group('detail', () {
    test('a film card carries the TMDb id and the screen type', () {
      final d = catalogue.detail(
        movie(),
        url: 'zm://movie/tmdb:872585',
        kind: ZKind.movie,
      );
      expect(d.id, 'tmdb:872585');
      expect(d.type, ProviderType.movie);
      expect(d.format, 'MOVIE');
      expect(d.score, 81);
    });

    test('a series card is the tv half', () {
      final d = catalogue.detail(
        series(),
        url: 'zm://tv/tmdb:1399',
        kind: ZKind.tv,
      );
      expect(d.id, 'tmdb:1399');
      expect(d.format, 'TV');
    });
  });
}
