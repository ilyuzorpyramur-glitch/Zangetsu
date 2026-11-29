import 'package:equatable/equatable.dart';

/// One anime episode airing event (from AniList AiringSchedule).
class AiringEntry extends Equatable {
  const AiringEntry({
    required this.malId,
    this.anilistId,
    required this.title,
    required this.coverUrl,
    required this.episode,
    required this.airsAtLocal,
    required this.format,
    this.altTitle,
    this.bannerUrl,
    this.synopsis,
    this.timeLabel,
    this.channel,
    this.aired,
    this.episodeTitle,
    this.kind = 'anime',
    this.releaseLabel,
  });

  final int? malId;

  /// AniList's id — what the catalogue's detail route is keyed by; MAL is only
  /// the fallback for the "my list" matcher.
  final int? anilistId;
  final String title;

  /// The other title AniList had (romaji when [title] is the English one).
  ///
  /// Kept because the "My List" filter falls back to matching titles, and a
  /// list entry saved from a source is usually the romaji spelling while
  /// AniList hands back the English one. Null when they're the same.
  final String? altTitle;
  final String? coverUrl;
  final int episode;
  final DateTime airsAtLocal;
  final String format;

  /// Wide 16:9 art (AniList `bannerImage`), for the New&Hot backdrop cards.
  /// Often null — the UI falls back to [coverUrl].
  final String? bannerUrl;

  /// Plain-text synopsis (AniList `description`), or null.
  final String? synopsis;

  /// "01:00" exactly as the catalogue server prints it (Moscow time).
  ///
  /// The app used to format this itself and a Russian UI showed "1:00 AM":
  /// the server builds every display string now, so nothing here depends on
  /// the device locale or on the intl clock patterns.
  final String? timeLabel;

  /// Japanese TV channel the episode airs on ("TV Tokyo"), when the
  /// catalogue knows it — AniList lists the broadcaster among the studios.
  final String? channel;

  /// Whether the episode has already aired (server clock).
  final bool? aired;

  /// The episode's own name in Russian, when the catalogue knows it — the
  /// calendar row prints "Серия 7 · Название" instead of a bare number.
  final String? episodeTitle;

  /// `anime` or `manga`: the calendar shows both kinds now. A manga row has no
  /// airtime and no episode — it marks the day a title is released.
  final String kind;

  /// Server-printed label for a manga row ("Выход манги"), so the phone never
  /// invents its own wording.
  final String? releaseLabel;

  bool get isManga => kind == 'manga';

  @override
  List<Object?> get props =>
      [malId, anilistId, title, altTitle, coverUrl, episode, airsAtLocal,
       format, bannerUrl, synopsis, timeLabel, channel, aired, episodeTitle,
       kind, releaseLabel];
}

/// One upcoming movie/TV title (from TMDB upcoming / on_the_air).
class ComingSoonEntry extends Equatable {
  const ComingSoonEntry({
    required this.tmdbId,
    required this.isTv,
    required this.title,
    required this.posterUrl,
    required this.releaseDate,
    this.backdropUrl,
    this.synopsis,
    this.episodeLabel,
    this.rank,
  });

  final int tmdbId;
  final bool isTv;
  final String title;
  final String? posterUrl;
  final DateTime? releaseDate;

  /// Wide 16:9 art (TMDB `backdrop_path`); falls back to [posterUrl].
  final String? backdropUrl;

  /// Plain-text synopsis (TMDB `overview`), or null.
  final String? synopsis;

  /// `S2E7` for a dated TV airing, null for a movie release (or a TV entry
  /// from a source that only knows premieres). A per-episode calendar lists
  /// the same series on many days, so without this the rows read as the same
  /// title repeated with nothing to tell them apart.
  final String? episodeLabel;

  /// Simkl's popularity rank — LOWER is more popular (Formula 1 sits at 14,
  /// obscure regional shows in the tens of thousands). Null when the feed has
  /// none, which is most movies. Used only for ordering a day's rows.
  final int? rank;

  @override
  List<Object?> get props => [
    tmdbId, isTv, title, posterUrl, releaseDate, backdropUrl, synopsis,
    episodeLabel, rank,
  ];
}
