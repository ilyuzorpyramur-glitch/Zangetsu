import 'dart:async';
import 'package:watch_app/core/hive/safe_box.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive/hive.dart';

import '../di/injector.dart';
import '../repository/source_repository.dart';
import '../state/active_source_cubit.dart';
import '../zmode/zmode_ids.dart';
import '../zmode/zmode_prefs.dart';
import '../app_mode.dart';
import 'content_mode.dart';

/// App-wide content mode (anime | manga | novel), persisted across launches.
/// Also remembers the active source separately per mode, so flipping to Manga
/// and back never disturbs the anime source selection.
class ContentModeCubit extends Cubit<ContentMode> {
  ContentModeCubit._(this._box, this._active, super.initial);

  final Box _box;
  final ActiveSourceCubit _active;

  static Future<ContentModeCubit> create(ActiveSourceCubit active) async {
    final box = await openBoxSafely('content_mode');
    return ContentModeCubit._(box, active, _restore(box));
  }

  static ContentMode _restore(Box box) {
    final stored = box.get('mode') as String?;
    if (stored == null) return ContentMode.anime;
    try {
      final mode = ContentMode.values.byName(stored);
      return _videoOnlyOnTv(mode);
    } catch (_) {
      return ContentMode.anime;
    }
  }

  /// The TV build carries video only: a stored reading mode (restored from a
  /// phone's settings sync) becomes Anime instead of opening a manga section
  /// the remote cannot navigate.
  /// The TV build shows video only. Adult video sections («Порно», «Хентай»)
  /// are part of the TV catalogue by the owner's request: they are ordinary
  /// video sections, and the 18+ switch in Privacy still gates their rows.
  static const bool kAdultVideoOnTv = true;

  static bool _isAdultVideo(ContentMode mode) =>
      mode == ContentMode.hentaiVideo || mode == ContentMode.porn;

  static ContentMode _videoOnlyOnTv(ContentMode mode) {
    if (!sl.isRegistered<AppMode>() || !sl<AppMode>().isTv) return mode;
    if (contentGroupOf(mode) != ContentGroup.moviesTv) {
      return ContentMode.anime;
    }
    if (!kAdultVideoOnTv && _isAdultVideo(mode)) return ContentMode.anime;
    return mode;
  }

  /// True if [id] is a currently-loaded source. [SourceRepository] is
  /// registered in the injector *after* this cubit, so it can't be a
  /// constructor dependency — looked up lazily here instead, the same way
  /// injector.dart itself guards optional-late dependencies (see
  /// `sl.isRegistered<PlaybackPrefs>()` there). By the time a user can tap
  /// the mode switcher, SourceRepository is long since registered; if for
  /// some reason it isn't yet, we can't validate, so trust the id rather
  /// than dropping a legitimate pick.
  bool _sourceStillLoaded(String id) {
    if (!sl.isRegistered<SourceRepository>()) return true;
    return sl<SourceRepository>().loadedSources.any((s) => s.id == id);
  }

  /// Cheap ID-only mode check; Mangayomi's key encodes its declared type.
  static bool _sourceInMode(String id, ContentMode m) =>
      sourceIdMatchesContentMode(id, m);

  /// No valid remembered source for [m] — don't leave a source from another
  /// mode active (the "enter Novel and the header still shows an anime source"
  /// bug). Keep the current pick if it already fits [m], otherwise land on the
  /// first loaded source of the mode. Guarded on SourceRepository like
  /// [_sourceStillLoaded]: if it isn't ready we can't enumerate, so leave the
  /// source alone.
  void _fallBackToModeSource(ContentMode m) {
    if (!sl.isRegistered<SourceRepository>()) return;
    if (_sourceInMode(_active.state, m)) return; // already fits — keep it
    // Zangetsu Mode on: the catalogue is our own in every mode, so entering
    // Manga must land on it rather than on an extension the user may not have.
    if (ZModePrefs.enabled && _sourceInMode(ZmodeIds.sourceId, m)) {
      _active.setSource(ZmodeIds.sourceId);
      return;
    }
    for (final s in sl<SourceRepository>().loadedSources) {
      // The metadata router ('zm') has no catalogue of its own in this build:
      // browse lands on a real site instead.
      if (s.id == ZmodeIds.sourceId) continue;
      if (_sourceInMode(s.id, m)) {
        _active.setSource(s.id);
        return;
      }
    }
  }

  /// Boot safety net: make the restored mode's active source belong to that
  /// mode. Called once after SourceRepository is registered so a novel-mode
  /// launch that restored an anime source self-corrects. No-op for anime and
  /// for any already-correct pick.
  void ensureSourceForMode() => _fallBackToModeSource(state);

  Future<void> setMode(ContentMode m) async {
    m = _videoOnlyOnTv(m);
    if (m == state) return;
    // Capture the outgoing mode/source BEFORE emitting or restoring anything
    // — read after a restore, this would park the newly-restored source
    // under the OUTGOING mode's key instead of what was really active there.
    final outgoingMode = state;
    final outgoingSource = _active.state;
    emit(m); // update the UI first; persistence below is fire-and-forget.

    // Restore the incoming mode's remembered source — but only if it's still
    // loaded. A stale/uninstalled id would otherwise leave Home silently
    // empty (ActiveSourceCubit emits it unvalidated and HomeCubit swallows
    // the resulting error into an empty section list).
    final remembered = _box.get('src.${m.name}') as String?;
    if (remembered != null &&
        remembered.isNotEmpty &&
        _sourceStillLoaded(remembered)) {
      _active.setSource(remembered);
    } else {
      // No valid remembered source for this mode — don't strand a reading mode
      // on the anime source that was active; land on a source of this mode.
      _fallBackToModeSource(m);
    }

    // Fire-and-forget; Hive serializes writes so ordering is preserved (same
    // rationale as ActiveSourceCubit.setSource). Each write catches its own
    // error so a failure can't surface as an unhandled zone error — the mode
    // switcher calls setMode without awaiting it — and can't block the other
    // key's write either.
    unawaited(
      _box
          .put('src.${outgoingMode.name}', outgoingSource)
          .catchError(
            (e) => debugPrint(
              '[ContentModeCubit] failed to park $outgoingSource: $e',
            ),
          ),
    );
    unawaited(
      _box
          .put('mode', m.name)
          .catchError(
            (e) => debugPrint(
              '[ContentModeCubit] failed to persist mode ${m.name}: $e',
            ),
          ),
    );
  }
}
