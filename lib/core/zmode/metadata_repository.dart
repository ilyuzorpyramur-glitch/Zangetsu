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
       _store = matchStore,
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
  final MatchStore _store;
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
    final kind = _browseKind();
    final rows = await _remote.home(kind: kind);
    _homeCache[kind] = rows;
    return rows;
  }

  bool get supportsFilters => true;

  /// Wire values for one catalogue request. Empty/null when the filter is not
  /// set, so an untouched sheet keeps the plain path.
  ({String? format, String? status, String? season, int? year, int? minScore, String sort})
  _wire(MetaFilters? f) {
    if (f == null) {
      return (
        format: null,
        status: null,
        season: null,
        year: null,
        minScore: null,
        sort: 'popular',
      );
    }
    final sort = switch (f.sort) {
      MetaSort.newest || MetaSort.trending => 'new',
      MetaSort.score => 'score',
      MetaSort.title => 'title',
      MetaSort.popularity => 'popular',
    };
    final format = switch (f.format) {
      MetaFormat.tv => 'TV',
      MetaFormat.tvShort => 'TV_SHORT',
      MetaFormat.movie => 'MOVIE',
      MetaFormat.special => 'SPECIAL',
      MetaFormat.ova => 'OVA',
      MetaFormat.ona => 'ONA',
      MetaFormat.music => 'MUSIC',
      _ => null,
    };
    final status = switch (f.status) {
      MetaStatus.releasing => 'RELEASING',
      MetaStatus.finished => 'FINISHED',
      MetaStatus.notYetReleased => 'NOT_YET_RELEASED',
      MetaStatus.cancelled => 'CANCELLED',
      _ => null,
    };
    final season = switch (f.season) {
      MetaSeason.winter => 'WINTER',
      MetaSeason.spring => 'SPRING',
      MetaSeason.summer => 'SUMMER',
      MetaSeason.fall => 'FALL',
      _ => null,
    };
    return (
      format: format,
      status: status,
      season: season,
      year: f.year,
      minScore: f.minScore,
      sort: sort,
    );
  }

  Future<({List<MediaItem> items, int total})> _browse(
    MetaFilters? f, {
    String? search,
    String sort = 'popular',
    int page = 1,
    String? row,
  }) {
    final w = _wire(f);
    return _remote.catalog(
      kind: _browseKind(),
      row: row,
      search: search,
      genre: (f?.genres.isEmpty ?? true) ? null : f!.genres.join(','),
      formatCode: w.format,
      statusCode: w.status,
      seasonCode: w.season,
      year: w.year,
      minScore: w.minScore,
      sort: f == null ? sort : w.sort,
      page: page,
    );
  }

  Future<List<MediaItem>> searchFiltered(
    String query, {
    MetaFilters? filters,
    int page = 1,
  }) async => (await _browse(filters, search: query, page: page)).items;

  Future<List<MediaItem>> tvSearchWithSourceRecovery(
    String query, {
    MetaFilters? filters,
  }) async => const <MediaItem>[];

  /// "See all" pages the server with the SAME question the row asked.
  ///
  /// The row id travels as-is: the server keeps one condition per shelf
  /// (`ROW_CONDS`), so «Фильмы», «Сериалы» and «В эфире» page their own list
  /// instead of falling back to the popular one.
  Future<List<MediaItem>> browseMore(BrowseMore more, int page) async {
    final r = await _browse(null, page: page, row: more.kind);
    return r.items;
  }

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
    final r = await _remote.catalog(search: query, kind: _browseKind());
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
      final r = await _browse(
        MetaFilters.fromJson(filtersJson),
        search: query,
        page: page,
      );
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
    final rawId = show.id;
    final anilistId = rawId.startsWith('al:')
        ? int.tryParse(rawId.substring(3))
        : null;
    final malId = rawId.startsWith('mal:')
        ? int.tryParse(rawId.substring(4))
        : null;
    // The «Фильмы/ТВ» tab addresses its titles by TMDb id: that catalogue is
    // TMDB's, and a film and a series share one id space there.
    final tmdbId = rawId.startsWith('tmdb:')
        ? int.tryParse(rawId.substring(5))
        : null;
    // A book is one row of our own catalogue: Flibusta's book has no AniList
    // or TMDb id, so the row id is its identity.
    final bookId = show.kind == ZKind.book ? int.tryParse(rawId) : null;
    // An E-Hentai gallery is one row of our catalogue as well.
    final hentaiId = show.kind == ZKind.hentai ? int.tryParse(rawId) : null;
    // A drama is one catalogue row too: its identity is the MyDramaList
    // showcase row on our server, not an AniList or TMDb number.
    final doramaId = show.kind == ZKind.dorama ? int.tryParse(rawId) : null;
    if (anilistId == null && malId == null && tmdbId == null &&
        bookId == null && hentaiId == null && doramaId == null) {
      throw _noMetadata();
    }
    final json = (bookId ?? hentaiId ?? doramaId) != null
        ? await _remote.titleById((bookId ?? hentaiId ?? doramaId)!)
        : tmdbId != null
        ? await _remote.titleByTmdb(tmdbId, kind: show.kind)
        : malId != null
        ? await _remote.titleByMal(malId, kind: show.kind)
        : await _remote.title(anilistId!);
    if (json == null) throw ProviderException('Тайтла нет в каталоге');
    final meta = _remote.detail(json, url: url, kind: show.kind);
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
          // Reading titles (manga/novel) are the opposite of the video case:
          // the reader fetches PAGES straight from the source
          // (`SourceRepository.pages(chapterUrl, sourceId: …)`), so a chapter
          // keeps the source's own url and the detail carries that source's
          // id. Rewriting it to `zm://…/ep/<n>` — which only the video
          // resolver understands — would leave the reader with nothing to ask.
          final reading = show.kind == ZKind.manga ||
              show.kind == ZKind.hentai ||
              show.kind == ZKind.novel ||
              show.kind == ZKind.book;
          // For video, the catalogue lists this episode and the source only
          // says where to play it: hand the player `zm://…/ep/<index>`, the
          // url PlaybackResolver maps straight back to this source's list.
          // Real episode names, already in Russian, come from the catalogue
          // (AniZip/TVDB + translation); the source itself only numbers them.
          final epTitles =
              (json['episode_titles'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
          final eps = <Episode>[];
          for (var i = 0; i < d.episodes.length; i++) {
            final e = d.episodes[i];
            eps.add(Episode(
              id: e.id,
              title: e.title,
              number: e.number,
              url: reading ? e.url : ZmodeIds.episodeUrl(show, i + 1),
              date: e.date,
              thumbnail: e.thumbnail,
              filler: e.filler,
              season: e.season,
              scanlator: e.scanlator,
              description: e.description,
              metaTitle: reading
                  ? e.metaTitle
                  : (epTitles['${i + 1}'] as String?) ?? e.metaTitle,
              rating: e.rating,
              runtimeMinutes: e.runtimeMinutes,
              unavailable: e.unavailable,
            ));
          }
          // Remember WHICH show this detail resolved to. Playback used to
          // re-find the title by name at play time, and a film and a series
          // can share one name (or, worse, one TMDb id) — that is how the
          // wrong video ended up under a card. The link the server gave is
          // the exact answer; keep it.
          if (!reading) {
            await _store.save(
              show,
              SourceMatch(
                sourceId: link['id'] as String,
                showUrl: d.url,
                showId: d.id,
                showTitle: d.title,
                pinned: false,
              ),
            );
          }
          return meta.copyWith(
            episodes: eps,
            sourceId: reading ? (link['id'] as String) : null,
          );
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
