import '../models/person.dart';

/// Skeleton build: person pages were filled from AniList / TMDB. With no
/// metadata provider there is nothing to load.
class PeopleService {
  PeopleService([Object? dio]);

  Future<PersonProfile?> load(PersonRef ref) async => null;
}
