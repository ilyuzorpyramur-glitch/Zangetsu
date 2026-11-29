import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../hive/safe_box.dart';

/// Which of a tracker's titles to show.
///
/// AniList carries romaji, English and native for every entry and its accounts
/// have their own preference, which we seed from on sign-in. Kept as our own
/// setting rather than leaning on the API's `userPreferred` field: that only
/// honours the account setting on AUTHENTICATED requests, so any public row
/// would keep drifting back to romaji while the library obeyed it.
///
/// This is the only thing left of the old metadata-provider preference: the
/// providers themselves (AniList/MAL/TMDB/Simkl/Shikimori catalogues) are gone
/// from this build, and title language still matters for the tracker lists.
enum TitleLanguage { romaji, english, native }

/// Where a title was opened from, so the Detail screen can name the catalogue
/// on its label. The catalogues themselves are removed in this build; the
/// value is still carried by the tracker screens that open titles.
enum PreferredProvider { anilist, mal, tmdb, simkl }

class MetadataProviderPrefs {
  MetadataProviderPrefs._(this._box);
  final Box _box;

  static const String boxName = 'metadata_provider';
  static const String _kTitleLang = 'titleLanguage';

  /// Bumped whenever the choice changes, so screens holding cached rows can
  /// reload without every one of them subscribing to Hive.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<MetadataProviderPrefs> open() async =>
      MetadataProviderPrefs._(await openBoxSafely(boxName));

  /// Romaji by default — AniList's own default.
  TitleLanguage get titleLanguage {
    final v = _box.get(_kTitleLang) as String?;
    return TitleLanguage.values.asNameMap()[v] ?? TitleLanguage.romaji;
  }

  /// Whether the user has ever chosen one. False means [seedTitleLanguage] may
  /// still adopt the AniList account's setting.
  bool get titleLanguageChosen => _box.get(_kTitleLang) != null;

  Future<void> setTitleLanguage(TitleLanguage l) async {
    if (titleLanguageChosen && l == titleLanguage) return;
    await _box.put(_kTitleLang, l.name);
    revision.value++;
  }

  /// Adopt the AniList account's own title language, but only when the user
  /// has never picked one here — signing in should fix the mismatch this
  /// setting exists for, and must never overwrite a deliberate choice.
  Future<void> seedTitleLanguage(TitleLanguage l) async {
    if (titleLanguageChosen) return;
    await setTitleLanguage(l);
  }
}
