import '../models/media_detail.dart';
import '../models/media_extras.dart';
import '../zmode/season_chain.dart';

/// Skeleton build: cast, crew and relations used to be fetched from AniList /
/// TMDB. Both are gone, so this answers nothing and the Detail tabs simply show
/// what the site itself supplied.
class MetadataEnrichment {
  MetadataEnrichment([Object? dio, Object? token, Object? prefs]);

  Future<List<SeasonEntry>> seasons(MediaDetail d) async => const [];

  Future<({List<CastMember> cast, List<MediaRelation> relations})> fetch(
    MediaDetail d,
  ) async => (cast: const <CastMember>[], relations: const <MediaRelation>[]);

  Future<int?> resolveMalId(MediaDetail d) async => null;

  Future<int?> resolveTmdbId(String title, String? year, bool isTv) async =>
      null;

  Future<int?> promoteMovieToAnimeMalId(MediaDetail d) async => null;
}
