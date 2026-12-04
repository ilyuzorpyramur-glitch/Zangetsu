import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'offline_profile_pin.dart';
import 'profile_lock_remote.dart';
import 'profile_lock_store.dart';

/// Profile locks for a build with no account and no server.
///
/// The PIN verifier lives only on this device: PBKDF2-HMAC-SHA256 with a
/// per-profile salt (see [OfflineProfilePin]), kept in `flutter_secure_storage`,
/// which is backed by the Android Keystore / iOS Keychain. There is no remote
/// authority to ask, so every decision is local and the store never depends on
/// a signed-in user.
class LocalProfileLockStore extends ProfileLockStore {
  LocalProfileLockStore({FlutterSecureStorage? storage})
    : _secure = storage ?? const FlutterSecureStorage(),
      super(storage: storage);

  final FlutterSecureStorage _secure;
  late final _pins = OfflineProfilePin(_secure);

  /// The verifier layout is versioned so a future change can migrate old
  /// entries instead of locking everyone out.
  static const int _version = 1;
  static const String _bioPrefix = 'local_profile_bio_';

  static String _pinKey(String profileId) =>
      'local_profile_pin_${Uri.encodeComponent(profileId)}';
  static String _bioKey(String profileId) =>
      '$_bioPrefix${Uri.encodeComponent(profileId)}';

  @override
  Future<bool> isLocked(String profileId) async {
    try {
      return await _pins.hasVersion(_pinKey(profileId), _version);
    } on FormatException {
      // A corrupt entry must block access rather than silently open the
      // profile: the user can clear it by setting a new PIN from the gate.
      return true;
    }
  }

  @override
  Future<Set<String>> lockedProfileIds(Iterable<String> ids) async {
    final result = <String>{};
    for (final id in ids) {
      if (await isLocked(id)) result.add(id);
    }
    return result;
  }

  @override
  Future<int?> pinLength(String profileId) async {
    try {
      return await _pins.pinLength(_pinKey(profileId), _version);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<bool> needsLegacyPin(String profileId) async => false;

  @override
  Future<bool> verify(
    String profileId,
    String pin, {
    String? localPin,
  }) async {
    try {
      final ok = await _pins.verify(_pinKey(profileId), pin, _version);
      if (ok) markUnlocked(profileId);
      return ok;
    } on ProfileLockException {
      rethrow;
    } on FormatException {
      return false;
    }
  }

  @override
  Future<bool> setPin(
    String profileId,
    String pin, {
    String? currentPin,
  }) async {
    if (!ProfileLockStore.isValidNewPin(pin)) {
      throw const ProfileLockException('invalid_pin');
    }
    if (await isLocked(profileId)) {
      if (currentPin == null || currentPin.isEmpty) {
        throw const ProfileLockException('invalid_pin');
      }
      // A wrong current PIN must not replace the verifier.
      if (!await verify(profileId, currentPin)) {
        throw const ProfileLockException('verification_failed');
      }
    }
    await _pins.save(_pinKey(profileId), pin, _version);
    markUnlocked(profileId);
    return true;
  }

  @override
  Future<void> clear(String profileId, {String? pin}) async {
    if (pin != null && pin.isNotEmpty && await isLocked(profileId)) {
      final ok = await verify(profileId, pin);
      if (!ok) throw const ProfileLockException('verification_failed');
    }
    lockEntry(profileId);
    await _secure.delete(key: _pinKey(profileId));
    await _secure.delete(key: _bioKey(profileId));
  }

  @override
  Future<void> forgetDeletedProfile(String owner, String profileId) async {
    lockEntry(profileId);
    await _secure.delete(key: _pinKey(profileId));
    await _secure.delete(key: _bioKey(profileId));
    await super.clear(profileId);
  }

  /// A full backup may be exported only when every locked profile has been
  /// unlocked in this session — locally that is the whole check.
  @override
  Future<void> requireBackupAccess() async {
    const prefix = 'local_profile_pin_';
    final all = await _secure.readAll();
    for (final key in all.keys) {
      if (!key.startsWith(prefix)) continue;
      final id = Uri.decodeComponent(key.substring(prefix.length));
      if (!isUnlocked(id)) {
        throw const ProfileLockException('profile_locked');
      }
    }
  }

  @override
  Future<bool> biometricEnabled(String profileId) async =>
      await _secure.read(key: _bioKey(profileId)) == '1';

  @override
  Future<void> setBiometricEnabled(
    String profileId,
    bool enabled, {
    String? pin,
  }) async {
    if (enabled) {
      if (pin == null || !await verify(profileId, pin)) {
        throw const ProfileLockException('verification_failed');
      }
      await _secure.write(key: _bioKey(profileId), value: '1');
    } else {
      await _secure.delete(key: _bioKey(profileId));
    }
  }
}
