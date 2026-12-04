import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestClient, PostgrestException;

class ProfileLockException implements Exception {
  const ProfileLockException(this.code, {this.retryAfter});
  final String code;
  final int? retryAfter;

  String get message => switch (code) {
    'biometric_cancelled' =>
      'Отпечаток не включён. Попробуйте ещё раз или отмените.',
    'invalid_pin' => 'Выберите пин-код из 4 или 6 цифр.',
    'verification_failed' => 'Неверный пин-код или код восстановления.',
    'rate_limited' => 'Слишком много попыток. Попробуйте позже.',
    'sign_in_required' => 'Войдите, чтобы пользоваться синхронизированным замком профиля.',
    'online_required' =>
      'Подключитесь к интернету, чтобы проверить замок профиля.',
    'offline_pin_unavailable' =>
      'Один раз подключитесь к интернету и откройте профиль пин-кодом, чтобы включить офлайн-доступ на этом устройстве.',
    'device_limit' =>
      'Слишком много устройств с отпечатком. Смените пин-код, чтобы сбросить их.',
    'profile_not_found' => 'Этот профиль больше недоступен.',
    'profile_locked' =>
      'Откройте все закрытые профили, прежде чем делать полный бэкап.',
    'backup_other_account' =>
      'На этом устройстве есть данные профилей другого аккаунта. Полный бэкап не может проверить их замки.',
    _ => 'Не удалось проверить замок профиля. Попробуйте ещё раз.',
  };
  @override
  String toString() => 'ProfileLockException($code)';
}

abstract interface class ProfileLockRemote {
  Future<Map<String, dynamic>> request(
    String action, {
    String? profileId,
    String? pin,
    String? newPin,
    String? secret,
  });
}

class PostgrestProfileLockRemote implements ProfileLockRemote {
  PostgrestProfileLockRemote(this._client, this._accessToken);
  final PostgrestClient _client;
  final String? Function() _accessToken;

  @override
  Future<Map<String, dynamic>> request(
    String action, {
    String? profileId,
    String? pin,
    String? newPin,
    String? secret,
  }) async {
    final token = _accessToken();
    if (token == null || token.isEmpty) {
      throw const ProfileLockException('sign_in_required');
    }
    final Object? result;
    try {
      result = await _client
          .setAuth(token)
          .rpc(
            'profile_lock',
            params: {
              'p_action': action,
              'p_profile_id': profileId,
              'p_pin': pin,
              'p_new_pin': newPin,
              'p_secret': secret,
            },
          )
          .timeout(const Duration(seconds: 15));
    } on PostgrestException catch (error) {
      if (error.code == 'PT403') {
        throw const ProfileLockException('profile_locked');
      }
      if (error.code == 'PGRST301' || error.code == 'PGRST303') {
        throw const ProfileLockException('sign_in_required');
      }
      throw const ProfileLockException('online_required');
    } catch (_) {
      // Never include RPC parameters or HTTP bodies in errors: they contain credentials.
      throw const ProfileLockException('online_required');
    }
    if (result is! Map) throw const ProfileLockException('invalid_response');
    final response = Map<String, dynamic>.from(result);
    if (response['ok'] != true) {
      throw ProfileLockException(
        response['error'] as String? ?? 'invalid_response',
        retryAfter: (response['retry_after'] as num?)?.toInt(),
      );
    }
    return response;
  }
}
