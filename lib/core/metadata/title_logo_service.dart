import '../models/media_item.dart';

/// Skeleton build: title logos and hero backdrops came from TMDB / Stremio
/// addons. Nothing is fetched now, so every lookup misses and the UI falls back
/// to the plain title and the poster art the site itself provides.
class TitleLogoService {
  TitleLogoService([Object? dio, this.addonLogoFor]);

  final Future<String?> Function(MediaItem)? addonLogoFor;

  static Future<void> init() async {}

  Future<void> prefetch(List<MediaItem> items) async {}

  Future<String?> logoFor(MediaItem item) async => null;

  String? cachedLogoFor(MediaItem item) => null;

  Future<String?> fallbackFor(MediaItem item, String failedUrl) async => null;

  Future<String?> bannerFor(MediaItem item) async => null;

  Future<String?> logoForPoster(MediaItem item) async => null;
}
