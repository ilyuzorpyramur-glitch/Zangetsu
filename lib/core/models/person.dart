import 'package:equatable/equatable.dart';

/// Where a person page's data comes from (and which query to run).
/// Where a person's page comes from. `dorama` is an actor of the Asian-drama
/// catalogue: MyDramaList has no AniList or TMDb id for them, so the server
/// builds their page from the drama site itself (`/api/v1/people/mdl/<id>`).
enum PersonSource { anilistCharacter, anilistStaff, tmdb, dorama }

/// A tappable reference to a person page — an anime character or voice
/// actor/staff (AniList), or a movie/TV person (TMDB). Carried on
/// [CastMember] so a cast card can open the person's page, and used for links
/// between pages (a character's voice actors, etc.). Runtime-only.
class PersonRef extends Equatable {
  const PersonRef({
    required this.id,
    required this.source,
    required this.name,
    this.photo,
    this.fromTitle,
  });

  final int id;
  final PersonSource source;

  /// The title the card was opened from (AniList id), for characters.
  ///
  /// AniList pools a few generic characters — its "Narrator" is credited in
  /// twenty-five unrelated shows — so the server narrows the "снимался в"
  /// list to this title's franchise when it knows where the card came from.
  final int? fromTitle;

  /// Shown as the page title while the full profile loads.
  final String name;

  /// Shown as the hero image while the full profile loads.
  final String? photo;

  @override
  List<Object?> get props => [id, source, name, photo, fromTitle];
}

/// One line of a person's card: "Рост — 160 см", "Дата рождения — 3 ноября".
class PersonFact extends Equatable {
  const PersonFact({required this.label, required this.value});

  final String label;
  final String value;

  factory PersonFact.fromJson(Map<String, dynamic> j) => PersonFact(
    label: (j['label'] as String?)?.trim() ?? '',
    value: (j['value'] as String?)?.trim() ?? '',
  );

  @override
  List<Object?> get props => [label, value];
}

/// A link on a person's card — the agency profile, Twitter, Instagram that
/// AniList keeps inside the biography. Shown as a button, not as text.
class PersonSocial extends Equatable {
  const PersonSocial({required this.label, required this.url, this.kind});

  final String label;
  final String url;

  /// twitter / instagram / youtube / … — picks the icon.
  final String? kind;

  factory PersonSocial.fromJson(Map<String, dynamic> j) => PersonSocial(
    label: (j['label'] as String?)?.trim() ?? '',
    url: (j['url'] as String?)?.trim() ?? '',
    kind: (j['kind'] as String?)?.trim(),
  );

  @override
  List<Object?> get props => [label, url, kind];
}

/// One award on a voice actor's page: what it was for, the ceremony it came
/// from and the year. Drawn as a badge with the caption under it.
class PersonAward extends Equatable {
  const PersonAward({
    required this.title,
    this.event,
    this.year,
    this.kind = 'award',
  });

  /// "Лучший начинающий актёр", "Best Supporting Actor".
  final String title;

  /// "5-я ежегодная премия Сэйю" — the ceremony.
  final String? event;

  /// The year it was given; null when the wiki does not say.
  final int? year;

  /// newcomer / supporting / lead / music / world / popular / award — picks
  /// the badge picture.
  final String kind;

  factory PersonAward.fromJson(Map<String, dynamic> j) => PersonAward(
    title: ((j['title'] as String?) ?? '').trim(),
    event: ((j['event'] as String?) ?? '').trim().isEmpty
        ? null
        : (j['event'] as String).trim(),
    year: (j['year'] as num?)?.toInt(),
    kind: ((j['kind'] as String?) ?? 'award').trim(),
  );

  @override
  List<Object?> get props => [title, event, year, kind];
}

/// A fully-loaded person profile shown on the person page.
class PersonProfile extends Equatable {
  const PersonProfile({
    required this.name,
    this.nativeName,
    this.photo,
    this.description,
    this.subtitle,
    this.works = const [],
    this.related = const [],
    this.seiyuu = const [],
    this.traits = const [],
    this.socials = const [],
    this.awards = const [],
    this.awardsNote,
  });

  final String name;
  final String? nativeName;
  final String? photo;

  /// Bio / description. May carry light HTML/markdown from AniList — the page
  /// strips tags and renders it as plain text.
  final String? description;

  /// Small line under the name, e.g. "Voice Actor" / "Acting".
  final String? subtitle;

  /// Media this person appears in / worked on.
  final List<PersonWork> works;

  /// Linked people shown as tappable chips: the voice actors of a character,
  /// or the characters a voice actor played.
  final List<PersonRef> related;

  /// Who voiced this character in the original (Japanese), with their photo
  /// and their own page behind a tap.
  final List<PersonRef> seiyuu;

  /// Facts from the wiki: birthday, height, weight, affiliation, abilities.
  final List<PersonFact> traits;

  /// Links that were plain text before: agency profile, Twitter, Instagram.
  final List<PersonSocial> socials;

  /// Awards, cut out of the biography on the server: each one is a badge with
  /// its caption under the picture.
  final List<PersonAward> awards;

  /// Why there are no awards — "в открытой базе их нет". Films' people come
  /// from TMDB, which carries no awards at all; the server checks Wikidata and
  /// says plainly when the base has nothing, instead of inventing a prize or
  /// silently hiding the section.
  final String? awardsNote;

  @override
  List<Object?> get props => [
    name,
    nativeName,
    photo,
    description,
    subtitle,
    works,
    related,
    seiyuu,
    traits,
    socials,
    awards,
    awardsNote,
  ];
}

/// One media entry on a person page (a role / appearance). Tapping opens the
/// title in the active source (searched by [title], like the Relations tab).
class PersonWork extends Equatable {
  const PersonWork({
    required this.title,
    this.romaji,
    this.cover,
    this.subtitle,
    this.malId,
    this.anilistId,
    this.tmdbId,
    this.tmdbIsTv = false,
    this.catalogueTitleId,
    this.inCatalogue = true,
    this.isReading = false,
  });

  final String title;

  /// Romaji title (AniList works), so a tap also matches Romaji-indexed sources.
  final String? romaji;

  final String? cover;

  /// e.g. the character voiced, the job, or the role.
  final String? subtitle;

  /// MAL id (AniList works) — the reliable signal for opening the exact title
  /// on the source. Null for TMDB works (matched by title instead). Reads in
  /// the catalogue [isReading] names: MAL numbers manga and anime separately.
  final int? malId;

  /// AniList's own id — the only identity many entries have (no MAL id).
  final int? anilistId;

  /// TMDb id of a film or series, so the card opens our catalogue page with
  /// its «Смотреть» button instead of searching a source by title.
  final int? tmdbId;

  /// True when [tmdbId] names a series (TMDb numbers the two halves apart).
  final bool tmdbIsTv;

  /// The row id of a drama in our catalogue. A drama has no TMDb or AniList
  /// id, so this is its identity and what a tap opens.
  final int? catalogueTitleId;

  /// Whether this work is a row of our own catalogue. Filming credits come
  /// from TMDB's full filmography, and most of it is not in the catalogue —
  /// those cards stay on the page as information instead of opening a page
  /// that has nothing behind it.
  final bool inCatalogue;

  /// True for a manga or light novel. An author's page is mostly these, and
  /// they cannot be opened on a video source.
  final bool isReading;

  @override
  List<Object?> get props => [
    title,
    romaji,
    cover,
    subtitle,
    malId,
    anilistId,
    tmdbId,
    tmdbIsTv,
    catalogueTitleId,
    inCatalogue,
    isReading,
  ];
}
