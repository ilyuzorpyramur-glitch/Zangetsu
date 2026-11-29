import 'streaming_service.dart';

/// Skeleton build: the streaming-service catalogue came from TMDB watch
/// providers. There is no provider now, so the list is always empty.
class StreamingProvidersService {
  StreamingProvidersService([Object? get]);

  Future<List<StreamingService>> list(String region) async => const [];

  void clearCache() {}
}
