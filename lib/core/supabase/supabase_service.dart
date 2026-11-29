import 'package:supabase_flutter/supabase_flutter.dart';

/// Access to the (optional) cloud backend.
///
/// This build ships with the cloud disabled (`Environment.cloudEnabled` is
/// false): `Supabase.initialize` never runs, so `Supabase.instance` would
/// assert. We hand back a local, offline client instead — it never talks to
/// the network on its own, every `currentUserId()` is null, and the sync
/// stores treat the app as local-only. When the owner plugs in their own
/// server later, one `Supabase.initialize` restores the normal path.
class SupabaseService {
  SupabaseClient? _offline;

  SupabaseClient get client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      // Not initialized: a local placeholder keeps every caller safe.
      return _offline ??= SupabaseClient(
        'https://offline.invalid',
        'offline-local-only',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
    }
  }

  /// The signed-in user's id, or null when signed out OR when Supabase isn't
  /// initialized yet (e.g. its boot init timed out on a dead network). Either
  /// way the stores treat it as local-only — never crashes on an uninitialized
  /// client (`Supabase.instance` asserts when init never ran).
  String? currentUserId() {
    try {
      return client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  /// Public URL for an avatar Storage object path (bucket public-read).
  String avatarUrl(String path) => client.storage.from('avatars').getPublicUrl(path);
}
