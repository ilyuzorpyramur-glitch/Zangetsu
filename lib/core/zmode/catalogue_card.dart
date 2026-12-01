import '../models/media_item.dart';
import 'remote_catalogue.dart';
import 'zmode_ids.dart';

/// One title in the swipeable card feed: everything a full-screen card shows,
/// plus the trailer the poster cuts to after three seconds.
class CatalogueCard {
  const CatalogueCard({
    required this.item,
    this.description,
    this.trailerUrl,
    this.format,
    this.year,
    this.country,
    this.score,
    this.status,
  });

  final MediaItem item;

  /// Russian blurb, already stripped of HTML by the server. Null when the
  /// catalogue has no Russian text for this title.
  final String? description;

  /// Our own 720p mp4 of the trailer. Null when the server has not cached one
  /// yet — the card then stays on the poster.
  final String? trailerUrl;

  final String? format;
  final int? year;
  final String? country;
  final double? score;
  final String? status;

  static CatalogueCard fromJson(RemoteCatalogue remote, Map<String, dynamic> j) {
    final desc = (j['description'] as String?)?.trim();
    return CatalogueCard(
      item: remote.item(j),
      description: (desc == null || desc.isEmpty) ? null : desc,
      trailerUrl: _absUrl(j['trailer_url'] as String?),
      format: (j['format'] as String?)?.trim(),
      year: (j['year'] as num?)?.toInt(),
      country: (j['country'] as String?)?.trim(),
      score: (j['score'] as num?)?.toDouble(),
      status: (j['status'] as String?)?.trim(),
    );
  }

  /// The server prints absolute URLs, but a relative one would otherwise turn
  /// into a 404 against the CDN instead of our catalogue.
  static String? _absUrl(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    return '${RemoteCatalogue.defaultBaseUrl}$url';
  }
}

/// One dated release in the calendar.
class CalendarEvent {
  const CalendarEvent({
    required this.date,
    required this.kind,
    required this.title,
    required this.label,
    this.time,
    this.cover,
    this.anilistId,
    this.tmdbId,
    this.rowId,
    this.idMal,
    this.score,
    this.episode,
    this.chapter,
    this.formatCode,
    this.source = 'premiere',
  });

  /// `YYYY-MM-DD` in Moscow time, exactly as the server printed it.
  final String date;

  /// `anime`, `movie`, `tv`, `dorama`, `manga`, `ranobe` or `book`.
  final String kind;
  final String title;

  /// Ready-to-print line: «Серия 7», «Глава 42», «Премьера».
  final String label;

  /// `HH:MM` for an episode with a known air time; null for a release date.
  final String? time;
  final String? cover;
  final int? anilistId;
  final int? tmdbId;
  final int? rowId;
  final int? idMal;
  final double? score;
  final int? episode;
  final String? chapter;
  final String? formatCode;

  /// `airing`, `chapter` or `premiere` — what kind of date this is.
  final String source;

  static CalendarEvent? fromJson(Map<String, dynamic> j) {
    final date = (j['date'] as String?) ?? '';
    final title = (j['title'] as String?)?.trim() ?? '';
    if (date.isEmpty || title.isEmpty) return null;
    return CalendarEvent(
      date: date,
      kind: (j['kind'] as String?) ?? 'anime',
      title: title,
      label: (j['label'] as String?) ?? '',
      time: (j['time'] as String?)?.trim(),
      cover: (j['cover'] as String?)?.trim(),
      anilistId: (j['anilist_id'] as num?)?.toInt(),
      tmdbId: (j['tmdb_id'] as num?)?.toInt(),
      rowId: (j['row_id'] as num?)?.toInt(),
      idMal: (j['id_mal'] as num?)?.toInt(),
      score: (j['score'] as num?)?.toDouble(),
      episode: (j['episode'] as num?)?.toInt(),
      chapter: j['chapter']?.toString(),
      formatCode: (j['format_code'] as String?)?.trim(),
      source: (j['src'] as String?) ?? 'premiere',
    );
  }

  ZKind get zkind => switch (kind) {
    'manga' => ZKind.manga,
    'ranobe' => ZKind.novel,
    'movie' => ZKind.movie,
    'tv' => ZKind.tv,
    'dorama' => ZKind.dorama,
    'book' => ZKind.book,
    _ => ZKind.anime,
  };

  /// The `zm://` identity the detail route understands, or null when the row
  /// carries no id we can open.
  String? get canonicalId {
    switch (kind) {
      case 'anime':
      case 'manga':
      case 'ranobe':
      case 'book':
        if ((anilistId ?? 0) > 0) return 'al:$anilistId';
        if ((tmdbId ?? 0) > 0) return 'tmdb:$tmdbId';
        if ((rowId ?? 0) > 0 && kind != 'anime') return '$rowId';
        return null;
      case 'movie':
      case 'tv':
        if ((tmdbId ?? 0) > 0) return 'tmdb:$tmdbId';
        if ((rowId ?? 0) > 0) return '$rowId';
        return null;
      default:
        return (rowId ?? 0) > 0 ? '$rowId' : null;
    }
  }

  /// Local midnight of [date] (the day the server named, not the phone's).
  DateTime get day {
    final parts = date.split('-');
    if (parts.length != 3) return DateTime.now();
    return DateTime(
      int.tryParse(parts[0]) ?? 1970,
      int.tryParse(parts[1]) ?? 1,
      int.tryParse(parts[2]) ?? 1,
    );
  }
}

/// A month of releases, grouped by day.
class CatalogueCalendar {
  const CatalogueCalendar({
    required this.month,
    required this.byDate,
    required this.counts,
  });

  /// `YYYY-MM`.
  final String month;
  final Map<String, List<CalendarEvent>> byDate;
  final Map<String, int> counts;

  static const empty = CatalogueCalendar(month: '', byDate: {}, counts: {});

  List<CalendarEvent> eventsOn(String date) => byDate[date] ?? const [];

  static CatalogueCalendar fromJson(Map<String, dynamic> j) {
    final byDate = <String, List<CalendarEvent>>{};
    for (final raw in (j['events'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final ev = CalendarEvent.fromJson(raw.cast<String, dynamic>());
      if (ev == null) continue;
      (byDate[ev.date] ??= []).add(ev);
    }
    // The server sorts, but a grouped list kept in arrival order is not
    // guaranteed to be; a day reads top-down by time.
    for (final list in byDate.values) {
      list.sort((a, b) => (a.time ?? '99:99').compareTo(b.time ?? '99:99'));
    }
    final counts = <String, int>{};
    for (final entry in (j['counts'] as Map? ?? const {}).entries) {
      final v = entry.value;
      if (v is num) counts['${entry.key}'] = v.toInt();
    }
    return CatalogueCalendar(
      month: (j['month'] as String?) ?? '',
      byDate: byDate,
      counts: counts,
    );
  }
}
