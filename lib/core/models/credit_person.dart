/// A person or company credited on a title, with the picture the details block
/// shows next to the name.
///
/// The catalogue resolves both: an author comes from AniList's staff edges
/// (id + photo, so the row can open their own page), a studio's picture is the
/// logo the server found once and cached.
class CreditPerson {
  const CreditPerson({
    required this.name,
    this.role,
    this.anilistId,
    this.photo,
  });

  final String name;

  /// "Original Creator", "Story & Art" — as the catalogue words it.
  final String? role;

  /// AniList staff id; null when the credit is a name only.
  final int? anilistId;

  /// The person's photo (AniList staff image).
  final String? photo;

  bool get openable => anilistId != null && anilistId! > 0;

  factory CreditPerson.fromJson(Map<String, dynamic> j) => CreditPerson(
    name: ((j['name_ru'] as String?) ?? (j['name'] as String?) ?? '').trim(),
    role: (j['role'] as String?)?.trim(),
    anilistId: (j['anilist_id'] as num?)?.toInt(),
    photo: (j['image'] as String?)?.trim(),
  );
}

class StudioCredit {
  const StudioCredit({required this.name, this.logo});

  final String name;
  final String? logo;

  factory StudioCredit.fromJson(Map<String, dynamic> j) => StudioCredit(
    name: (j['name'] as String?)?.trim() ?? '',
    logo: (j['logo'] as String?)?.trim(),
  );
}
