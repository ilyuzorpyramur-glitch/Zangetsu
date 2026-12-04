import 'package:flutter/foundation.dart';

import '../translation/plain_text_translation_service.dart';

/// Russian for episode names and synopses.
///
/// Episode titles/synopses arrive in English from AniList, AniZip and TMDB.
/// [TitleRu] translates *show* titles through Shikimori/TMDB, and [MetaRu]'s
/// free-text lane is disabled — so this small service runs the plain Google
/// translation endpoint for the handful of strings the episode list shows and
/// keeps them in memory for the session.
class EpisodeRu extends ChangeNotifier {
  EpisodeRu._();
  static final EpisodeRu instance = EpisodeRu._();

  static final RegExp _cyrillic = RegExp('[А-Яа-яЁё]');
  static final RegExp _latin = RegExp('[A-Za-z]');

  final PlainTextTranslationService _mt = PlainTextTranslationService();
  final Map<String, String> _cache = {};
  final Set<String> _pending = {};
  final Set<String> _failed = {};

  /// The translated string when it is ready, else [raw].
  String text(String? raw) {
    final t = (raw ?? '').trim();
    if (t.isEmpty) return '';
    return _cache[t] ?? t;
  }

  /// Queue a translation. Safe to call from build.
  void request(String? raw) {
    final t = (raw ?? '').trim();
    if (t.isEmpty || t.length > 2400) return;
    if (!_latin.hasMatch(t) || _cyrillic.hasMatch(t)) return;
    if (_cache.containsKey(t) || _pending.contains(t) || _failed.contains(t)) {
      return;
    }
    _pending.add(t);
    _mt
        .translate(t, sourceLanguage: 'en', targetLanguage: 'ru')
        .then((ru) {
          if (ru.trim().isEmpty) return;
          _cache[t] = ru.trim();
          notifyListeners();
        })
        .catchError((Object _) {
          _failed.add(t);
        })
        .whenComplete(() => _pending.remove(t));
  }
}
