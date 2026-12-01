import 'package:flutter/material.dart';
import 'package:zangetsu_source_bridge/zangetsu_source_bridge.dart';

import '../mangayomi/mangayomi_source_id.dart';
import '../models/provider_info.dart';

/// The app-wide content mode. Anime is the default and covers the whole
/// existing video app (anime + movie sources); manga/novel are reading modes.
enum ContentMode { anime, dorama, manga, hentai, novel, book }

bool sourceIdMatchesContentMode(String sourceId, ContentMode mode) {
  final mangayomiType = mangayomiContentTypeOf(sourceId);
  if (mangayomiType != null) {
    return switch (mode) {
      ContentMode.anime ||
      ContentMode.dorama => mangayomiType == MangayomiContentType.video,
      ContentMode.manga => mangayomiType == MangayomiContentType.manga,
      ContentMode.hentai => mangayomiType == MangayomiContentType.manga,
      ContentMode.novel => mangayomiType == MangayomiContentType.novel,
      ContentMode.book => mangayomiType == MangayomiContentType.novel,
    };
  }
  return switch (mode) {
    ContentMode.anime =>
      !sourceId.startsWith('mihon:') && !sourceId.startsWith('lnr:'),
    // Dramas live only in our own catalogue: the server holds the MDL
    // showcase and the Kodik/Alloha links, no third-party extension.
    ContentMode.dorama => sourceId == 'zm',
    // Our own catalogue ('zm') serves manga too: with Zangetsu Mode on the
    // reading mode must not be forced onto a third-party extension just
    // because the id does not start with 'mihon:'.
    ContentMode.manga =>
      sourceId.startsWith('mihon:') || sourceId == 'zm',
    // The 18+ tab is our own catalogue only: its galleries and their pages are
    // resolved by the server, no third-party extension is involved.
    ContentMode.hentai => sourceId == 'zm',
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
    ContentMode.hentai => 'Hentai',
    ContentMode.novel => 'Novel',
    ContentMode.book => 'Book',
  };

  IconData get icon => switch (this) {
    ContentMode.anime => Icons.play_circle_outline_rounded,
    ContentMode.dorama => Icons.theater_comedy_outlined,
    ContentMode.manga => Icons.auto_stories_outlined,
    ContentMode.hentai => Icons.local_fire_department_outlined,
    ContentMode.novel => Icons.menu_book_outlined,
    ContentMode.book => Icons.library_books_outlined,
  };

  bool get isReading =>
      this != ContentMode.anime && this != ContentMode.dorama;

  /// Which provider types belong to this mode. Anime mode keeps both video
  /// types so today's mixed anime/movie source list is unchanged.
  bool matchesProvider(ProviderType t) => switch (this) {
    ContentMode.anime =>
      t == ProviderType.anime || t == ProviderType.movie,
    ContentMode.dorama => t == ProviderType.movie,
    ContentMode.manga || ContentMode.hentai => t == ProviderType.manga,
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
