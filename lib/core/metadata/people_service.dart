import 'package:dio/dio.dart';

import '../models/person.dart';
import '../zmode/remote_catalogue.dart';

class PeopleService {
  /// [dio] exists for tests (a client whose adapter answers with a canned
  /// catalogue payload). In the app the service builds its own client against
  /// the catalogue's public URL — the shared Dio has no base URL and an 8 s
  /// budget meant for source extractors.
  PeopleService({Dio? dio}) : _remote = RemoteCatalogue(dio: dio);

  final RemoteCatalogue _remote;

  /// A character card, or a voice actor's page (the seiyuu chips open these).
  Future<PersonProfile?> load(PersonRef ref) async {
    switch (ref.source) {
      case PersonSource.anilistCharacter:
        return _character(ref);
      case PersonSource.anilistStaff:
        return _staff(ref);
      case PersonSource.tmdb:
        return _tmdb(ref);
    }
  }

  /// A film/TV actor's page: the catalogue assembles it on the server from
  /// TMDB and Wikidata (`/api/v1/people/{tmdb_id}`) — the phone never calls
  /// either source itself.
  Future<PersonProfile?> _tmdb(PersonRef ref) async {
    final j = await _remote.person(ref.id);
    if (j == null) return null;
    final original = (j['name_original'] as String?)?.trim();
    final name = (j['name'] as String?)?.trim();
    return PersonProfile(
      name: (name != null && name.isNotEmpty) ? name : ref.name,
      // The Latin spelling under the Russian one: an actor is searched for by
      // both, and the header has room for one extra line.
      nativeName:
          (original != null &&
              original.isNotEmpty &&
              original.toLowerCase() != (name ?? '').toLowerCase())
          ? original
          : null,
      photo: (j['image'] as String?) ?? ref.photo,
      description: j['description'] as String?,
      subtitle: (j['role'] as String?)?.trim(),
      traits: _facts(j['traits']),
      socials: _socials(j['socials']),
      awards: _awards(j['awards']),
      awardsNote: (j['awards_note'] as String?)?.trim(),
      works: [
        for (final w
            in (j['works'] as List? ?? const []).cast<Map<String, dynamic>>())
          PersonWork(
            title: (w['title'] ?? '') as String,
            cover: w['cover'] as String?,
            subtitle: [
              if (((w['year'] as String?) ?? '').isNotEmpty) w['year'],
              if (((w['role'] as String?) ?? '').isNotEmpty) w['role'],
            ].join(' · '),
            tmdbId: (w['tmdb_id'] as num?)?.toInt(),
            tmdbIsTv: (w['media_type'] as String?) == 'tv',
            inCatalogue: (w['in_catalogue'] as bool?) ?? false,
          ),
      ],
    );
  }

  Future<PersonProfile?> _character(PersonRef ref) async {
    final j = await _remote.character(ref.id, fromTitle: ref.fromTitle);
    if (j == null) return null;
    final works = (j['works'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final seiyuu = <PersonRef>[];
    for (final s
        in (j['seiyuu'] as List? ?? const []).cast<Map<String, dynamic>>()) {
      final ru = (s['name_ru'] as String?)?.trim();
      final orig = (s['name'] as String?)?.trim();
      final native = (s['native'] as String?)?.trim();
      final label = (ru != null && ru.isNotEmpty) ? ru : (orig ?? '');
      if (label.isEmpty) continue;
      final id = (s['id'] as num?)?.toInt();
      if (id == null) {
        // No AniList id: nothing to open, but the name still belongs on the
        // card — keep it as a plain (untappable) chip.
        seiyuu.add(
          PersonRef(
            id: 0,
            source: PersonSource.anilistStaff,
            name: native != null && native.isNotEmpty
                ? '$label ($native)'
                : label,
          ),
        );
        continue;
      }
      seiyuu.add(
        PersonRef(
          id: id,
          source: PersonSource.anilistStaff,
          name: native != null && native.isNotEmpty
              ? '$label ($native)'
              : label,
          photo: s['image'] as String?,
        ),
      );
    }
    return PersonProfile(
      name: (j['name'] ?? ref.name) as String,
      nativeName: j['name_native'] as String?,
      photo: (j['image'] as String?) ?? ref.photo,
      description: j['description'] as String?,
      traits: _facts(j['traits']),
      seiyuu: seiyuu,
      subtitle: 'Персонаж',
      works: [
        for (final w in works)
          PersonWork(
            title: (w['title'] ?? '') as String,
            romaji: w['romaji'] as String?,
            cover: w['cover'] as String?,
            subtitle: (w['format'] as String?) ?? '',
            malId: (w['mal_id'] as num?)?.toInt(),
            anilistId: (w['anilist_id'] as num?)?.toInt(),
            isReading: switch (w['format_code'] ?? w['format']) {
              'MANGA' || 'NOVEL' || 'ONE_SHOT' => true,
              _ => false,
            },
          ),
      ],
    );
  }

  Future<PersonProfile?> _staff(PersonRef ref) async {
    final j = await _remote.staff(ref.id);
    if (j == null) return null;
    final roles = <PersonRef>[];
    for (final r
        in (j['roles'] as List? ?? const []).cast<Map<String, dynamic>>()) {
      final id = (r['anilist_id'] as num?)?.toInt();
      final name = (r['name'] as String?)?.trim();
      if (id == null || name == null || name.isEmpty) continue;
      roles.add(
        PersonRef(
          id: id,
          source: PersonSource.anilistCharacter,
          name: name,
          photo: r['image'] as String?,
        ),
      );
    }
    final works = (j['works'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    return PersonProfile(
      name: (j['name'] ?? ref.name) as String,
      nativeName: j['name_native'] as String?,
      photo: (j['image'] as String?) ?? ref.photo,
      description: j['description'] as String?,
      traits: _facts(j['traits']),
      socials: _socials(j['socials']),
      // The badge under the name: the server sends the person's own role
      // («Сэйю», «Мангака», «Автор»). Every Japanese profile used to be called
      // «Сэйю», so the mangaka's page named her a voice actor.
      subtitle: personRoleLabel(j),
      awards: _awards(j['awards']),
      related: roles,
      works: [
        for (final w in works)
          PersonWork(
            title: (w['title'] ?? '') as String,
            romaji: w['romaji'] as String?,
            cover: w['cover'] as String?,
            subtitle: [
              if ((w['role'] as String?)?.isNotEmpty == true) w['role'],
              if ((w['format'] as String?)?.isNotEmpty == true) w['format'],
            ].join(' · '),
            malId: (w['mal_id'] as num?)?.toInt(),
            anilistId: (w['anilist_id'] as num?)?.toInt(),
            isReading: switch (w['format_code'] ?? w['format']) {
              'MANGA' || 'NOVEL' || 'ONE_SHOT' => true,
              _ => false,
            },
          ),
      ],
    );
  }

  static List<PersonFact> _facts(Object? raw) => [
    for (final f in ((raw as List?) ?? const []).cast<Map<String, dynamic>>())
      if (((f['label'] as String?) ?? '').trim().isNotEmpty)
        PersonFact.fromJson(f),
  ];

  static List<PersonAward> _awards(Object? raw) => [
    for (final a in ((raw as List?) ?? const []).cast<Map<String, dynamic>>())
      if (((a['title'] as String?) ?? '').trim().isNotEmpty)
        PersonAward.fromJson(a),
  ];

  static List<PersonSocial> _socials(Object? raw) => [
    for (final f in ((raw as List?) ?? const []).cast<Map<String, dynamic>>())
      if (((f['url'] as String?) ?? '').trim().isNotEmpty)
        PersonSocial.fromJson(f),
  ];
}

/// The badge under a person's name: whatever the server worked out from the
/// person's own occupations («Сэйю», «Мангака», «Автор»), falling back to the
/// old language guess for older servers.
String personRoleLabel(Map<String, dynamic> j) {
  final role = (j['role'] as String?)?.trim();
  if (role != null && role.isNotEmpty) return role;
  return (j['language'] as String?) == 'Japanese' ? 'Сэйю' : 'Создатель';
}
