import '../models/episode.dart';
import '../models/provider_info.dart';

/// One episode's fetched extras. Any field may be null (source lacked it).
typedef EpisodeMeta = ({
  String? title,
  String? overview,
  String? image,
  double? rating,
  int? runtime,
  String? airDate,
});

/// Skeleton build: the app has no metadata provider any more, so per-episode
/// titles, synopses, stills and runtimes are never fetched. The API is kept so
/// the screens that used it compile unchanged; the episode list is shown
/// exactly as the site returned it.
class EpisodeMetadataService {
  EpisodeMetadataService([Object? dio]);

  static const String boxName = 'episode_meta';

  Future<Map<int, EpisodeMeta>> animeEpisodeMeta(int malId) async => const {};

  Future<Map<int, EpisodeMeta>> tvEpisodeMeta(int tmdbId, int season) async =>
      const {};

  Future<int?> animeSeasonNumber(int malId) async => null;

  Future<List<Episode>> enrich({
    required List<Episode> episodes,
    required ProviderType type,
    int? malId,
    int? tmdbId,
    bool tmdbIsTv = false,
  }) async => episodes;

  static int absoluteEpisodeNumber({
    required int seasonEpisodeNumber,
    required int seasonEpisodeCount,
    required int absoluteBase,
    required int minNumInSeason,
    required int maxNumInSeason,
  }) {
    final usesAbsolute =
        minNumInSeason > 1 || maxNumInSeason > seasonEpisodeCount;
    return usesAbsolute
        ? seasonEpisodeNumber
        : absoluteBase + seasonEpisodeNumber;
  }
}
