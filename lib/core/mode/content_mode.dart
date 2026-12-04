import 'package:flutter/material.dart';
import 'package:zangetsu_source_bridge/zangetsu_source_bridge.dart';

import '../mangayomi/mangayomi_source_id.dart';
import '../models/provider_info.dart';

/// The app-wide content mode. Anime is the default and covers the whole
/// existing video app (anime + movie sources); manga/novel are reading modes.
enum ContentMode {
  anime,
  hentaiVideo,
  porn,
  dorama,
  manga,
  comics,
  hentai,
  pornComics,
  novel,
  book,
}

/// The three top-level sections the app is organised into.
///
/// The switcher used to show every section in one long scrolling row and the
/// labels no longer fit; My List had the same problem with ten kind tabs. Both
/// now lead with these three groups, and the group's sections are the second
/// level inside it. The grouping is purely presentational: a saved title keeps
/// its own mode and is placed in a group by its provider type, so nothing in
/// the library has to be re-added.
enum ContentGroup { moviesTv, mangaComics, novelsBooks }

/// A mode by its persisted [ContentMode.name], or null when a stored name no
/// longer exists (an older or newer build wrote it).
ContentMode? contentModeNamed(String? name) {
  if (name == null) return null;
  for (final mode in ContentMode.values) {
    if (mode.name == name) return mode;
  }
  return null;
}

/// Which group a section belongs to. Video sections (anime, movies, doramas,
/// 18+ video) are all one group; everything read is split into comics/manga
/// and novels/books.
ContentGroup contentGroupOf(ContentMode mode) => switch (mode) {
  ContentMode.anime ||
  ContentMode.dorama ||
  ContentMode.hentaiVideo ||
  ContentMode.porn => ContentGroup.moviesTv,
  ContentMode.manga ||
  ContentMode.comics ||
  ContentMode.hentai ||
  ContentMode.pornComics => ContentGroup.mangaComics,
  ContentMode.novel || ContentMode.book => ContentGroup.novelsBooks,
};

extension ContentGroupX on ContentGroup {
  /// The section a group opens on when it is picked — the first one in the
  /// owner's order, which is also the mode screens keyed by a [ContentMode]
  /// expect for that group.
  ContentMode get defaultMode => switch (this) {
    ContentGroup.moviesTv => ContentMode.anime,
    ContentGroup.mangaComics => ContentMode.manga,
    ContentGroup.novelsBooks => ContentMode.novel,
  };

  /// Which provider types belong to the group. Mirrors [defaultMode]'s
  /// [ContentMode.matchesProvider], so a library filtered by the group matches
  /// one filtered by the section it opens on.
  bool matchesProvider(ProviderType t) => switch (this) {
    ContentGroup.moviesTv => t == ProviderType.anime || t == ProviderType.movie,
    ContentGroup.mangaComics => t == ProviderType.manga,
    ContentGroup.novelsBooks => t == ProviderType.novel,
  };
}

bool sourceIdMatchesContentMode(String sourceId, ContentMode mode) {
  final mangayomiType = mangayomiContentTypeOf(sourceId);
  if (mangayomiType != null) {
    return switch (mode) {
      ContentMode.anime ||
      ContentMode.dorama ||
      ContentMode.hentaiVideo ||
      ContentMode.porn => mangayomiType == MangayomiContentType.video,
      ContentMode.manga ||
      ContentMode.hentai ||
      ContentMode.comics ||
      ContentMode.pornComics => mangayomiType == MangayomiContentType.manga,
      ContentMode.novel => mangayomiType == MangayomiContentType.novel,
      ContentMode.book => mangayomiType == MangayomiContentType.novel,
    };
  }
  return switch (mode) {
    ContentMode.anime =>
      !sourceId.startsWith('mihon:') && !sourceId.startsWith('lnr:'),
    // Dramas used to live only in our own catalogue. The catalogue now
    // comes from TMDB on the phone, so playback is the ordinary video sweep:
    // Kodik and Alloha both carry Asian dramas, and the rest of the video
    // extensions are free to answer too.
    ContentMode.dorama =>
      !sourceId.startsWith('mihon:') && !sourceId.startsWith('lnr:'),
    // Our own catalogue ('zm') serves manga too: with Zangetsu Mode on the
    // reading mode must not be forced onto a third-party extension just
    // because the id does not start with 'mihon:'.
    ContentMode.manga =>
      sourceId.startsWith('mihon:') || sourceId == 'zm',
    // The 18+ tab is our own catalogue only: its galleries and their pages are
    // resolved by the server, no third-party extension is involved.
    ContentMode.hentai => sourceId == 'zm',
    // «Хентай» (video) and «Порно» live only in our catalogue as well: the
    // cards, their tags and the stream are resolved by the server.
    ContentMode.hentaiVideo ||
    ContentMode.porn => sourceId == 'zm' || sourceId.contains('eporner'),
    // Comics read through the MangaDex provider (chapters and pages come from
    // our server); the catalogue itself is ours.
    ContentMode.comics ||
    ContentMode.pornComics => sourceId == 'zm' || sourceId.contains('mangadex'),
    ContentMode.novel =>
      sourceId.startsWith('lnr:') || sourceId == 'zm',
    // Books live only in our own catalogue: the reader is the novel reader,
    // and Flibusta is reached through the server, never directly.
    ContentMode.book => sourceId == 'zm',
  };
}

extension ContentModeX on ContentMode {
  String get label => switch (this) {
    // "Streaming", not "Anime": this mode covers all video — anime, movies and
    // series — so the switcher/history read "Streaming" rather than the narrower
    // "Anime". (The enum value stays `anime` — only the user-facing label moved.)
    ContentMode.anime => 'Streaming',
    ContentMode.dorama => 'Dorama',
    ContentMode.manga => 'Manga',
    ContentMode.hentai => 'Hentai manga',
    ContentMode.hentaiVideo => 'Hentai',
    ContentMode.porn => 'Porn',
    ContentMode.comics => 'Comics',
    ContentMode.pornComics => 'Porn comics',
    ContentMode.novel => 'Novel',
    ContentMode.book => 'Book',
  };

  IconData get icon => switch (this) {
    ContentMode.anime => Icons.play_circle_outline_rounded,
    ContentMode.dorama => Icons.theater_comedy_outlined,
    ContentMode.manga => Icons.auto_stories_outlined,
    ContentMode.hentai => Icons.local_fire_department_outlined,
    ContentMode.hentaiVideo => Icons.animation_outlined,
    ContentMode.porn => Icons.explicit_outlined,
    ContentMode.comics => Icons.auto_stories_rounded,
    ContentMode.pornComics => Icons.import_contacts_rounded,
    ContentMode.novel => Icons.menu_book_outlined,
    ContentMode.book => Icons.library_books_outlined,
  };

  /// Reading modes open the page/chapter reader; video modes open the player.
  bool get isReading => switch (this) {
    ContentMode.manga ||
    ContentMode.hentai ||
    ContentMode.comics ||
    ContentMode.pornComics ||
    ContentMode.novel ||
    ContentMode.book => true,
    ContentMode.anime ||
    ContentMode.hentaiVideo ||
    ContentMode.porn ||
    ContentMode.dorama => false,
  };

  /// Sections whose whole catalogue is 18+: the switcher and the section
  /// header mark them pink and with a «+18» badge, and none of their rows may
  /// leak into an ordinary feed.
  bool get isNsfw => switch (this) {
    ContentMode.hentai ||
    ContentMode.hentaiVideo ||
    ContentMode.porn ||
    ContentMode.pornComics => true,
    _ => false,
  };

  /// Which provider types belong to this mode. Anime mode keeps both video
  /// types so today's mixed anime/movie source list is unchanged.
  bool matchesProvider(ProviderType t) => switch (this) {
    ContentMode.anime =>
      t == ProviderType.anime || t == ProviderType.movie,
    ContentMode.dorama => t == ProviderType.movie,
    ContentMode.manga ||
    ContentMode.hentai ||
    ContentMode.comics ||
    ContentMode.pornComics => t == ProviderType.manga,
    ContentMode.hentaiVideo ||
    ContentMode.porn => t == ProviderType.movie,
    ContentMode.novel => t == ProviderType.novel,
    ContentMode.book => t == ProviderType.novel,
  };
}

/// Filters a source map to the entries visible in [mode]. In anime mode this
/// is a no-op over an anime/movie-only source set — the hard requirement that
/// today's anime-mode source list never changes.
Map<String, T> filterSourcesForMode<T>(
  Map<String, T> sources,
  ContentMode mode,
  ProviderType Function(T) typeOf,
) => Map.fromEntries(
  sources.entries.where((e) => mode.matchesProvider(typeOf(e.value))),
);
