import 'package:flutter/foundation.dart' show debugPrint;

import '../error/exceptions.dart';
import '../models/episode.dart';
import '../models/home_section.dart';
import '../models/media_detail.dart';
import '../models/media_item.dart';
import '../models/video_source.dart';
import '../playback/source_health_store.dart';
import '../repository/catalogue_repository.dart';
import '../repository/source_repository.dart';
import 'match_store.dart';
import 'metadata_filters.dart';
import 'remote_catalogue.dart';
import 'metadata_provider_prefs.dart';
import 'playback_resolver.dart';
import 'source_matcher.dart';
import 'source_score_store.dart';
import 'zmode_ids.dart';
import 'zmode_source_prefs.dart';

import '../di/injector.dart';

/// The catalogue, with **no metadata provider behind it**.
///
/// This build is a skeleton: the design and the app logic stay, every external
/// metadata source (AniList, MyAnimeList, Shikimori, TMDB, Simkl) is gone.
/// Browsing therefore answers nothing — Home, Search and Detail are empty until
/// our own catalogue is plugged in here.
///
/// Playback logic is untouched: a title that is opened from an installed site
/// (a source url) still resolves its episode list and streams through
/// [PlaybackResolver]. Only the `zm://` metadata urls have no provider.
class MetadataRepository implements CatalogueRepository {
  MetadataRepository({
    required SourceRepository sources,
    required SourceMatcher matcher,
    required MatchStore matchStore,
    required ZSourcePrefs sourcePrefs,
    required ZKind Function() browseKind,
    SourceHealthStore? health,
    List<({String id, String name})> Function(ZKind)? candidates,
  }) : _browseKind = browseKind,
       _sources = sources,
       _matcher = matcher,
       _playback = PlaybackResolver(
         matcher: matcher,
         sources: sources,
         store: matchStore,
         prefs: sourcePrefs,
         health:
             health ??
             (sl.isRegistered<SourceHealthStore>()
                 ? sl<SourceHealthStore>()
                 : SourceHealthStore()),
         candidates: candidates ?? _defaultCandidates(sources),
         scores: sl.isRegistered<SourceScoreStore>()
             ? sl<SourceScoreStore>()
             : null,
       ) {
    _playback.bindTitleLookup(titleFor);
  }

  static List<({String id, String name})> Function(ZKind) _defaultCandidates(
    SourceRepository sources,
  ) => (kind) => sources.pickableSources;

  final SourceRepository _sources;
  final RemoteCatalogue _remote = RemoteCatalogue();
  final PlaybackResolver _playback;
  final SourceMatcher _matcher;
  final ZKind Function() _browseKind;

  /// Exposed so [PlaybackResolver] can be registered in DI and accessed
  /// directly for cache invalidation on playback errors.
  PlaybackResolver get playbackResolver => _playback;

  final Map<ZKind, List<HomeSection>> _homeCache = {};
  int _homeCacheGeneration = 0;

  void Function(ZKind kind, List<HomeSection> rows)? onStreamHomeCached;

  void clearHomeCache() {
    _homeCacheGeneration++;
    _homeCache.clear();
  }

  List<HomeSection>? peekHomeCache(ZKind kind) => _homeCache[kind];

  Future<List<HomeSection>> ensureHomeCached(ZKind kind) async =>
      _homeCache[kind] ?? const <HomeSection>[];

  /// Titles seen on this run, so `sources()` can resolve a title by name
  /// without a metadata round-trip.
  final _titles = <String, ({String title, String? alt, int? malId})>{};

  final _cuts = <String, String>{};

  String _cutFor(String zmEpisodeUrl) => _cuts[zmEpisodeUrl] ?? 'sub';

  /// Kept so callers written against the old repository compile; nothing in
  /// this build answers it.
  Future<T> _noProvider<T>() => Future.error(_noMetadata());

  static ProviderException _noMetadata() => ProviderException(
    'В этой сборке нет источника метаданных',
  );

  @override
  String get sourceId => ZmodeIds.sourceId;

  @override
  List<({String id, String name})> get loadedSources => [
    (id: ZmodeIds.sourceId, name: displayName(ZmodeIds.sourceId)),
  ];

  @override
  bool hasSource(String sourceId) => sourceId == ZmodeIds.sourceId;

  @override
  String displayName(String sourceId) => 'Каталог';

  String nameForKind(ZKind kind) => 'Каталог';

  Future<MediaItem?> canonicalFor(MediaItem sourceItem) async => null;

  @override
  void syncSearchCache() {}

  @override
  Future<void> clearHttpCache() async {}

  @override
  Future<List<HomeSection>> home({
    String category = 'sub',
    String? sourceId,
  }) async {
    final rows = await _remote.home();
    _homeCache[_browseKind()] = rows;
    return rows;
  }

  bool get supportsFilters => false;

  Future<List<MediaItem>> searchFiltered(
    String query, {
    MetaFilters? filters,
    int page = 1,
  }) async => const <MediaItem>[];

  Future<List<MediaItem>> tvSearchWithSourceRecovery(
    String query, {
    MetaFilters? filters,
  }) async => const <MediaItem>[];

  Future<List<MediaItem>> browseMore(BrowseMore more, int page) async =>
      const <MediaItem>[];

  Future<MediaItemPage> streamingServicePage(
    int providerId, {
    String query = '',
    MetaFilters filters = const MetaFilters(),
    int page = 1,
  }) async => const MediaItemPage(items: [], hasMore: false);

  @override
  Future<List<MediaItem>> search(
    String query, {
    String category = 'sub',
    String? sourceId,
  }) async {
    final r = await _remote.catalog(search: query);
    return r.items;
  }

  @override
  Future<({List<MediaItem> items, SourceOutcome outcome})> searchStatus(
    String query, {
    String category = 'sub',
    String? sourceId,
    String? filtersJson,
    bool cache = false,
    int page = 1,
  }) async {
    try {
      final r = await _remote.catalog(search: query, page: page);
      return (
        items: r.items,
        outcome: r.items.isEmpty ? SourceOutcome.empty : SourceOutcome.ok,
      );
    } catch (_) {
      return (items: const <MediaItem>[], outcome: SourceOutcome.error);
    }
  }

  @override
  Future<MediaDetail> detail(
    String url, {
    String category = 'sub',
    String? sourceId,
    void Function(MediaDetail partial)? onPartial,
    PreferredProvider? prefer,
    bool Function()? abandoned,
  }) async {
    final show = ZmodeIds.parseShow(url);
    // A plain source url still goes straight to the source that owns it.
    if (show == null) {
      return _sources.detail(url, category: category, sourceId: sourceId);
    }
    final anilistId = int.tryParse(show.id.replaceFirst('al:', ''));
    if (anilistId == null) throw _noMetadata();
    final json = await _remote.title(anilistId);
    if (json == null) throw ProviderException('Тайтла нет в каталоге');
    final meta = _remote.detail(json, url: url);
    _titles[show.key] = (
      title: meta.title,
      alt: meta.englishTitle,
      malId: meta.malId,
    );
    if (onPartial != null && !(abandoned?.call() ?? false)) onPartial(meta);
    // Which sources carry this title is decided on the server; here we only
    // ask the source itself for its episode list.
    final links = (json['source_links'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    for (final link in links) {
      if (abandoned?.call() ?? false) break;
      try {
        final d = await _sources.detail(
          link['url'] as String,
          category: category,
          sourceId: link['id'] as String,
        );
        if (d.episodes.isNotEmpty) {
          return meta.copyWith(episodes: d.episodes);
        }
      } catch (e) {
        debugPrint('[metadata] source ${link['id']} failed: $e');
      }
    }
    return meta;
  }

  @override
  Future<List<Episode>> episodes(
    String url, {
    String category = 'sub',
    String? sourceId,
  }) async => const <Episode>[];

  @override
  Future<List<VideoSource>> sources(
    String episodeUrl, {
    String? sourceId,
    bool fast = false,
  }) async {
    final cut = _cutFor(episodeUrl);
    if (sourceId != null &&
        sourceId.isNotEmpty &&
        sourceId != ZmodeIds.sourceId) {
      final named = await _playback.sourcesFrom(
        episodeUrl,
        sourceId,
        fast: fast,
        category: cut,
      );
      final parsed = ZmodeIds.parseEpisode(episodeUrl);
      final explicitlySelected =
          parsed != null && _matcher.sourceForTitle(parsed.show) == sourceId;
      if (named.isNotEmpty || explicitlySelected) return named;
    }
    return _playback.sources(episodeUrl, fast: fast, category: cut);
  }

  Future<({List<VideoSource> streams, String sourceId})> sourcesWhere(
    String episodeUrl,
    bool Function(List<VideoSource> streams) accept,
  ) async => _noProvider();

  @override
  Future<({List<VideoSource> sources, bool done})> polledSources(
    String episodeUrl, {
    String? sourceId,
  }) async =>
      _playback.polledSources(episodeUrl, category: _cutFor(episodeUrl));

  /// Title metadata for play-time resolution — nothing to look up in this
  /// build, so the cached (or empty) title is returned as is.
  Future<({String title, String? alt, int? malId})> titleFor(
    ZCanonical c,
  ) async => _titles[c.key] ?? (title: '', alt: null, malId: null);

  /// The last-known browse kind; kept for callers that ask before a load.
  ZKind get browseKind => _browseKind();
}
