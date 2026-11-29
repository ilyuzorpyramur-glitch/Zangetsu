import '../models/person.dart';
import '../zmode/remote_catalogue.dart';

/// Character profiles for the detail screen's Cast tab.
///
/// The catalogue (our VPS) serves the Russian biography and every title the
/// character appears in; nothing here talks to AniList directly.
class PeopleService {
  PeopleService([Object? dio]);

  final RemoteCatalogue _remote = RemoteCatalogue();

  Future<PersonProfile?> load(PersonRef ref) async {
    if (ref.source != PersonSource.anilistCharacter) return null;
    final j = await _remote.character(ref.id);
    if (j == null) return null;
    final works = (j['works'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final seiyuu = <String>[];
    for (final s in (j['seiyuu'] as List? ?? const [])
        .cast<Map<String, dynamic>>()) {
      final ru = (s['name_ru'] as String?)?.trim();
      final orig = (s['name'] as String?)?.trim();
      final native = (s['native'] as String?)?.trim();
      final label = (ru != null && ru.isNotEmpty) ? ru : (orig ?? '');
      if (label.isEmpty) continue;
      seiyuu.add(
        native != null && native.isNotEmpty ? '$label ($native)' : label,
      );
    }
    return PersonProfile(
      name: (j['name'] ?? ref.name) as String,
      nativeName: j['name_native'] as String?,
      photo: (j['image'] as String?) ?? ref.photo,
      description: j['description'] as String?,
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
}
