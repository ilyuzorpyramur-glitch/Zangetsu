import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:hive/hive.dart';

import '../../core/supabase/auth_user.dart';
import '../../core/supabase/supabase_service.dart';
import '../../core/zmode/remote_catalogue.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

/// Auth view-state. [user] is the app-owned [AuthUser] when authenticated.
class AuthState extends Equatable {
  const AuthState({
    this.status = AuthStatus.unknown,
    this.user,
    this.avatarUrl,
    this.busy = false,
    this.error,
    this.needsReconnect = false,
  });

  final AuthStatus status;
  final AuthUser? user;
  final String? avatarUrl;
  final bool busy;
  final bool needsReconnect;
  final String? error;

  bool get isLoggedIn => status == AuthStatus.authenticated && user != null;
  String get displayName =>
      user?.name.isNotEmpty == true ? user!.name : (user?.email ?? '');

  AuthState copyWith({
    AuthStatus? status,
    AuthUser? Function()? user,
    String? Function()? avatarUrl,
    bool? busy,
    String? Function()? error,
    bool? needsReconnect,
  }) => AuthState(
    status: status ?? this.status,
    user: user != null ? user() : this.user,
    avatarUrl: avatarUrl != null ? avatarUrl() : this.avatarUrl,
    busy: busy ?? this.busy,
    error: error != null ? error() : this.error,
    needsReconnect: needsReconnect ?? this.needsReconnect,
  );

  @override
  List<Object?> get props => [
    status,
    user?.id,
    user?.name,
    user?.email,
    avatarUrl,
    busy,
    error,
    needsReconnect,
  ];
}

/// Hataru accounts live on our own catalogue server.
///
/// The class keeps the shape the rest of the app already expects (a bloc with
/// [AuthState], `login`, `signUp`, `logout`, `ensureFreshSession`), but there is
/// no Supabase behind it any more: a JWT from `/api/v1/auth/*` is stored in the
/// `auth_cache` box and proved against `/auth/me`. The endpoint list is small on
/// purpose — register, log in, restore, rename, recover — and every other part
/// of the app only reacts to [AuthState.isLoggedIn].
class AuthCubit extends Cubit<AuthState> {
  AuthCubit([SupabaseService? _unused, Dio? dio])
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: RemoteCatalogue.defaultBaseUrl,
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 20),
            )),
        super(const AuthState());

  final Dio _dio;

  static const String cacheBoxName = 'auth_cache';
  static const String _userKey = 'user';
  static const String _tokenKey = 'token';

  /// How long to wait before re-testing a session that just failed the test.
  static const Duration revalidateCooloff = Duration(seconds: 60);
  bool _revalidating = false;
  DateTime? _lastRevalidate;

  Box? get _cache => Hive.isBoxOpen(cacheBoxName) ? Hive.box(cacheBoxName) : null;

  String? get _token {
    final raw = _cache?.get(_tokenKey);
    return raw is String && raw.isNotEmpty ? raw : null;
  }

  bool get hasLiveSession => _token != null;

  /// Bearer token for the app's own API calls (comments, progress sync).
  String? get token => _token;

  AuthUser? _readCachedUser() {
    try {
      final raw = _cache?.get(_userKey);
      if (raw is String && raw.isNotEmpty) {
        return AuthUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {
      /* malformed cache → treat as none */
    }
    return null;
  }

  void _persist(AuthUser u, String token) {
    try {
      _cache?.put(_userKey, jsonEncode(u.toJson()));
      _cache?.put(_tokenKey, token);
    } catch (e) {
      debugPrint('[auth] cache write failed: $e');
    }
  }

  void _clearCache() {
    try {
      _cache?.delete(_userKey);
      _cache?.delete(_tokenKey);
    } catch (_) {}
  }

  AuthUser _userFromJson(Map<String, dynamic> user) => AuthUser(
        id: '${user['id']}',
        name: (user['display_name'] as String?) ?? '',
        email: (user['email'] as String?) ?? '',
      );

  Options get _authed => Options(headers: {'Authorization': 'Bearer $_token'});

  String _errorOf(Object e) {
    if (e is DioException) {
      final data = e.response?.data;
      if (data is Map && data['detail'] is String) return data['detail'] as String;
      final code = e.response?.statusCode;
      if (code == 401) return 'Invalid email or password';
      if (code == 409) return 'Эта почта уже зарегистрирована';
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.connectionError) {
        return 'Нет связи с сервером — проверьте интернет';
      }
    }
    return 'Something went wrong';
  }

  /// Restore the stored session on boot. Optimistic: a cached user shows at
  /// once, the token is proved in the background.
  Future<void> restore() async {
    final cached = _readCachedUser();
    if (cached != null && _token != null) {
      emit(state.copyWith(status: AuthStatus.authenticated, user: () => cached));
      unawaited(_validate(hadCache: true));
      return;
    }
    await _validate(hadCache: false);
  }

  Future<void> _validate({required bool hadCache}) async {
    final token = _token;
    if (token == null) {
      if (!hadCache) {
        emit(state.copyWith(status: AuthStatus.unauthenticated, user: () => null));
      }
      return;
    }
    try {
      final res = await _dio.get('/api/v1/auth/me', options: _authed);
      final user = _userFromJson((res.data as Map).cast<String, dynamic>());
      _persist(user, token);
      emit(state.copyWith(
        status: AuthStatus.authenticated,
        user: () => user,
        needsReconnect: false,
      ));
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 401 || code == 403) {
        // The token is really dead. Keep the cached identity only long enough to
        // ask for the password again — never wipe the local library over it.
        if (hadCache) {
          emit(state.copyWith(needsReconnect: true));
        } else {
          _clearCache();
          emit(state.copyWith(
            status: AuthStatus.unauthenticated,
            user: () => null,
            needsReconnect: false,
          ));
        }
        return;
      }
      // Network trouble says nothing about the session.
      if (hadCache) emit(state.copyWith(needsReconnect: true));
      if (!hadCache) {
        emit(state.copyWith(status: AuthStatus.unauthenticated, user: () => null));
      }
    } catch (_) {
      if (!hadCache) {
        emit(state.copyWith(status: AuthStatus.unauthenticated, user: () => null));
      }
    }
  }

  Future<bool> ensureFreshSession() async {
    final token = _token;
    if (token == null) return false;
    try {
      await _dio.get('/api/v1/auth/me', options: _authed);
      if (state.needsReconnect) emit(state.copyWith(needsReconnect: false));
      return true;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) return false;
      return hasLiveSession;
    } catch (_) {
      return hasLiveSession;
    }
  }

  Future<void> revalidateIfFlagged({bool force = false}) async {
    if (!state.needsReconnect || _revalidating) return;
    final last = _lastRevalidate;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < revalidateCooloff) {
      return;
    }
    _revalidating = true;
    _lastRevalidate = DateTime.now();
    try {
      await ensureFreshSession();
    } finally {
      _revalidating = false;
    }
  }

  Future<bool> login(String email, String password) async {
    emit(state.copyWith(busy: true, error: () => null));
    try {
      final res = await _dio.post('/api/v1/auth/login',
          data: {'email': email.trim(), 'password': password});
      final map = (res.data as Map).cast<String, dynamic>();
      final user = _userFromJson((map['user'] as Map).cast<String, dynamic>());
      _persist(user, map['token'] as String);
      emit(state.copyWith(
        status: AuthStatus.authenticated,
        user: () => user,
        busy: false,
        needsReconnect: false,
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(busy: false, error: () => _errorOf(e)));
      return false;
    }
  }

  Future<bool> signUp(String name, String email, String password) async {
    emit(state.copyWith(busy: true, error: () => null));
    try {
      final res = await _dio.post('/api/v1/auth/register', data: {
        'email': email.trim(),
        'password': password,
        if (name.trim().isNotEmpty) 'display_name': name.trim(),
      });
      final map = (res.data as Map).cast<String, dynamic>();
      final user = _userFromJson((map['user'] as Map).cast<String, dynamic>());
      _persist(user, map['token'] as String);
      emit(state.copyWith(
        status: AuthStatus.authenticated,
        user: () => user,
        busy: false,
        needsReconnect: false,
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(busy: false, error: () => _errorOf(e)));
      return false;
    }
  }

  /// Ask the server to issue a reset code. Returns null on success, or a
  /// message to show. `mailed` tells the UI whether the code went by e-mail
  /// (a build without an SMTP mailbox cannot send one — see [_sendCode]).
  Future<({String? error, bool mailed})> requestReset(String email) async {
    try {
      final res = await _dio.post('/api/v1/auth/request-reset',
          data: {'email': email.trim()});
      final mailed = (res.data as Map)['mailed'] == true;
      return (error: null, mailed: mailed);
    } catch (e) {
      return (error: _errorOf(e), mailed: false);
    }
  }

  /// Kept for the existing "forgot password" sheet: same request, error string.
  Future<String?> sendRecovery(String email) async {
    final r = await requestReset(email);
    if (r.error != null) return r.error;
    return null;
  }

  Future<bool> confirmReset(String email, String code, String password) async {
    emit(state.copyWith(busy: true, error: () => null));
    try {
      await _dio.post('/api/v1/auth/reset', data: {
        'email': email.trim(),
        'code': code.trim(),
        'password': password,
      });
      emit(state.copyWith(busy: false));
      return true;
    } catch (e) {
      emit(state.copyWith(busy: false, error: () => _errorOf(e)));
      return false;
    }
  }

  /// Rename the account. The profile editor keeps viewer-profile names and the
  /// account name in step, so this must not fail silently.
  Future<bool> updateName(String name) async {
    if (_token == null) return true; // guest profile: nothing to rename
    try {
      final res = await _dio.put('/api/v1/auth/me',
          data: {'display_name': name.trim()}, options: _authed);
      final user = _userFromJson((res.data as Map).cast<String, dynamic>());
      _persist(user, _token!);
      emit(state.copyWith(user: () => user));
      return true;
    } catch (e) {
      debugPrint('[auth] rename failed: $e');
      return false;
    }
  }

  /// The catalogue server keeps no avatars yet; a picked photo stays local to
  /// the viewer profile. Kept so the signup screen's call still compiles.
  Future<bool> updateAvatar(String path) async => false;


  /// Password re-entry for the "reconnect" banner: the token died, the person
  /// is still the same one, so logging in again with their e-mail revives the
  /// session without touching the local library.
  Future<bool> reconnect(String password) async {
    final email = state.user?.email ?? _readCachedUser()?.email;
    if (email == null || email.isEmpty) return false;
    return login(email, password);
  }

  /// TV pairing used to adopt a Supabase session created on the phone. Our
  /// accounts have no cross-device pairing yet, so there is nothing to adopt —
  /// the phone and the TV each sign in with the same e-mail instead.
  Future<void> adoptCurrentSession() async {}

  Future<void> logout() async {
    _clearCache();
    emit(const AuthState(status: AuthStatus.unauthenticated));
  }
}
