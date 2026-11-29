import 'package:flutter/foundation.dart';

/// One season of a franchise, as the Relations tab draws it.
@immutable
class SeasonEntry {
  const SeasonEntry({
    required this.number,
    required this.title,
    this.anilistId,
    this.malId,
    this.cover,
    this.episodes,
    this.isCurrent = false,
  });

  final int number;
  final String title;
  final int? anilistId;
  final int? malId;
  final String? cover;
  final int? episodes;
  final bool isCurrent;
}

/// Skeleton build: the season walk was AniList-native. With no metadata
/// provider there is no chain to walk, so this answers an empty list and the
/// Relations tab shows only what the site supplied.
class SeasonChain {
  SeasonChain([Object? api, Object? meta]);

  static const int maxSeasons = 8;

  Future<List<SeasonEntry>> of({
    int? anilistId,
    int? malId,
    String? title,
    String? cover,
  }) async => const [];
}
