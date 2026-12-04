import 'package:flutter/foundation.dart';

import '../di/injector.dart';
import '../playback/watch_history.dart';
import '../profiles/profile_scope.dart';
import '../profiles/viewer_profile.dart';
import '../../features/auth/auth_cubit.dart';
import 'social_api.dart';

/// Keeps the watch history on the device and on the Hataru account in step.
///
/// The local Hive copy is the source of truth while watching (it never waits
/// for the network); this class reconciles it with `/api/v1/me/progress` when
/// there is an account: pull first (a new device gets its progress back), then
/// push what is newer locally. Both directions are newest-wins, so running it
/// twice, or from two devices at once, cannot move progress backwards.
class ProgressSync {
  ProgressSync._();

  static bool _running = false;

  static SocialApi _api() =>
      SocialApi(token: sl<AuthCubit>().token);

  /// Pull + push in one go. Silent: sync trouble must never interrupt playback.
  static Future<void> syncNow() async {
    if (_running) return;
    if (!sl.isRegistered<AuthCubit>() || !sl.isRegistered<WatchHistory>()) return;
    final auth = sl<AuthCubit>();
    if (!auth.hasLiveSession) return;
    _running = true;
    try {
      final history = sl<WatchHistory>();
      final api = _api();
      final profileId = sl.isRegistered<ViewerProfileStore>()
          ? sl<ViewerProfileStore>().activeId
          : kDefaultProfileId;

      // 1. Pull: rows the account knows and this device doesn't (or knows older).
      final local = {
        for (final e in history.all()) '${e.sourceId}::${e.showId}': e.updatedAt,
      };
      for (final row in await api.pullProgress(profileId: profileId)) {
        final key = '${row['source_id']}::${row['show_id']}';
        final remoteAt = (row['updated_at'] as num?)?.toInt() ?? 0;
        if ((local[key] ?? 0) >= remoteAt) continue;
        await history.save(HistoryEntry(
          sourceId: '${row['source_id']}',
          showId: '${row['show_id']}',
          showTitle: '${row['show_title'] ?? ''}',
          cover: row['cover'] as String?,
          showUrl: '${row['show_url'] ?? ''}',
          category: '${row['category'] ?? 'sub'}',
          episodeId: '${row['episode_id'] ?? ''}',
          episodeNumber: (row['episode_number'] as num?)?.toDouble(),
          episodeUrl: '${row['episode_url'] ?? ''}',
          position: Duration(milliseconds: (row['position_ms'] as num?)?.toInt() ?? 0),
          duration: Duration(milliseconds: (row['duration_ms'] as num?)?.toInt() ?? 0),
          updatedAt: remoteAt,
        ));
      }

      // 2. Push: everything local; the server keeps the newer one per show.
      await api.pushProgress(history.all(), profileId: profileId);
    } catch (e) {
      debugPrint('[progress-sync] skipped: $e');
    } finally {
      _running = false;
    }
  }
}
