import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../app_config.dart';
import '../backup/library_backup.dart';
import '../backup/settings_backup.dart';
import '../di/injector.dart';
import '../profiles/profile_lock_store.dart';
import '../profiles/viewer_profile.dart';

/// Local Wi-Fi sync between two Hataru installs: no server, no internet.
///
/// The receiving device (usually the TV) opens a tiny HTTP server on a random
/// port and shows a QR code with `hataru://sync?h=<ip>&p=<port>&t=<token>`.
/// The phone scans it and can either push its library/settings to the TV or
/// pull the TV's copy back. The token is a 128-bit random value carried only
/// by the QR on screen, so nothing on the network can talk to the endpoint
/// without having seen the code in the same room.
class LanSyncException implements Exception {
  const LanSyncException(this.message);
  final String message;
  @override
  String toString() => message;
}

class LanSyncEndpoint {
  const LanSyncEndpoint({
    required this.host,
    required this.port,
    required this.token,
  });

  final String host;
  final int port;
  final String token;

  String get baseUrl => 'http://$host:$port';

  /// What the QR image encodes. Custom scheme so a phone camera does not try
  /// to open a browser tab.
  String get qrData => 'hataru://sync?h=$host&p=$port&t=$token';

  static const String scheme = 'hataru';
  static const String host_ = 'sync';

  static LanSyncEndpoint? parse(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    Uri? uri;
    try {
      uri = Uri.parse(text);
    } catch (_) {
      return null;
    }
    if (uri.scheme != scheme || uri.host != host_) return null;
    final h = uri.queryParameters['h'];
    final p = int.tryParse(uri.queryParameters['p'] ?? '');
    final t = uri.queryParameters['t'];
    if (h == null || h.isEmpty || p == null || p <= 0 || t == null) {
      return null;
    }
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(t)) return null;
    return LanSyncEndpoint(host: h, port: p, token: t);
  }
}

/// The picture of the other device, shown after scanning.
class LanSyncHello {
  const LanSyncHello({
    required this.device,
    required this.appVersion,
    required this.profiles,
    required this.activeProfile,
  });

  final String device;
  final String appVersion;
  final List<({String id, String name, bool locked})> profiles;
  final String? activeProfile;

  String get profileSummary => profiles.map((p) => p.name).join(', ');

  static LanSyncHello fromJson(Map<String, dynamic> json) {
    final rows = <({String id, String name, bool locked})>[];
    for (final raw in (json['profiles'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final id = raw['id'];
      final name = raw['name'];
      if (id is! String || name is! String) continue;
      rows.add((id: id, name: name, locked: raw['locked'] == true));
    }
    return LanSyncHello(
      device: json['device'] as String? ?? 'Hataru',
      appVersion: json['appVersion'] as String? ?? '',
      profiles: rows,
      activeProfile: json['active'] as String?,
    );
  }
}

/// Builds and applies the transferable data. Both halves reuse the same
/// codecs the file backup uses, so a LAN copy and a backup file restore
/// exactly the same boxes.
class LanSyncPayload {
  static const String app = 'hataru-sync';
  static const int version = 1;

  static const Set<String> libraryBoxes = {
    'my_list',
    'watch_history',
    'read_history',
    'read_positions',
    'list_status',
  };

  /// `viewer_profiles` is excluded from the settings half on purpose: the
  /// snapshot carries one explicit profiles codec instead, so there is a
  /// single writer and a predictable merge.
  static const Set<String> _settingsExcluded = {'viewer_profiles'};

  static Map<String, dynamic> build() => {
    'app': app,
    'version': version,
    'createdAt': DateTime.now().toUtc().toIso8601String(),
    'settings': SettingsBackup().build(exclude: _settingsExcluded),
    'profiles': sl.isRegistered<ViewerProfileStore>()
        ? sl<ViewerProfileStore>().exportLocalSnapshot()
        : null,
    'library': LibraryBackup().build(),
  };

  /// Only the bundle shape is trusted from the wire: each half is re-merged
  /// key by key by the same code that restores a backup file.
  static Future<void> apply(Object? raw) async {
    if (raw is! Map) {
      throw const LanSyncException('Непонятный ответ устройства');
    }
    final data = Map<String, dynamic>.from(raw);
    if (data['app'] != app) {
      throw const LanSyncException('Это не данные Hataru');
    }
    if ((data['version'] as num? ?? 0) > version) {
      throw const LanSyncException('Данные от более новой версии Hataru');
    }
    final settings = data['settings'];
    if (settings is Map) {
      await SettingsBackup().merge(
        Map<String, dynamic>.from(settings),
        exclude: _settingsExcluded,
      );
    }
    final profiles = data['profiles'];
    if (profiles is Map && sl.isRegistered<ViewerProfileStore>()) {
      await sl<ViewerProfileStore>().mergeLocalSnapshot(
        Map<String, dynamic>.from(profiles),
      );
    }
    final library = data['library'];
    if (library is Map) {
      await LibraryBackup().merge(Map<String, dynamic>.from(library));
    }
    if (sl.isRegistered<ViewerProfileStore>()) {
      try {
        await sl<ViewerProfileStore>().loadForUser(attemptRemote: false);
      } catch (_) {}
    }
  }
}

/// Server half: runs on the device that shows the QR.
class LanSyncServer {
  LanSyncServer({
    required this.deviceName,
    this.onUnlock,
    this.onEvent,
  });

  final String deviceName;

  /// Called when a phone not yet trusted in this session asks to unlock
  /// [profileId]. The TV must ask its viewer before returning true; only then
  /// does the caller become trusted for the rest of the session.
  final Future<bool> Function(String profileId, String? deviceName)? onUnlock;

  /// Human-readable progress for the receiving screen.
  final void Function(String message)? onEvent;

  HttpServer? _server;
  LanSyncEndpoint? _endpoint;
  Timer? _expiry;

  /// Peer address -> the profile it was allowed to open, for this session.
  /// Trust is per profile on purpose: approving "open my profile" must not
  /// let the same phone open a different, still-locked profile.
  final _trusted = <String, String>{};

  LanSyncEndpoint? get endpoint => _endpoint;

  Future<LanSyncEndpoint> start() async {
    await stop();
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _server = server;
    final host = await _lanAddress();
    final token = _randomToken();
    final endpoint = LanSyncEndpoint(host: host, port: server.port, token: token);
    _endpoint = endpoint;
    server.listen(
      _handle,
      onError: (Object _) {},
      cancelOnError: false,
    );
    // A code left on screen stops working after 10 minutes.
    _expiry = Timer(const Duration(minutes: 10), stop);
    return endpoint;
  }

  Future<void> stop() async {
    _expiry?.cancel();
    _expiry = null;
    final server = _server;
    _server = null;
    _endpoint = null;
    if (server != null) {
      try {
        await server.close(force: true);
      } catch (_) {}
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      final endpoint = _endpoint;
      final token = request.uri.queryParameters['t'];
      if (endpoint == null || token != endpoint.token) {
        response.statusCode = HttpStatus.forbidden;
        await response.close();
        return;
      }
      response.headers.contentType = ContentType.json;
      switch ('${request.method} ${request.uri.path}') {
        case 'GET /hello':
          await _writeJson(response, await _helloJson());
        case 'GET /pull':
          onEvent?.call('Телефон забирает данные');
          await _writeJson(response, LanSyncPayload.build());
        case 'POST /push':
          final body = await _readJson(request);
          await LanSyncPayload.apply(body);
          onEvent?.call('Данные с телефона сохранены');
          await _writeJson(response, {'ok': true});
        case 'POST /unlock':
          final body = await _readJson(request);
          final id = body['profile'];
          final device = body['device'] is String
              ? body['device'] as String
              : null;
          final peer = request.connectionInfo?.remoteAddress.address ?? '';
          var ok = false;
          if (id is String && onUnlock != null) {
            ok = _trusted[peer] == id ? true : await onUnlock!(id, device);
            if (ok && peer.isNotEmpty) _trusted[peer] = id;
          }
          if (ok) onEvent?.call('Профиль разблокирован с телефона');
          await _writeJson(response, {'ok': ok});
        default:
          response.statusCode = HttpStatus.notFound;
          await response.close();
      }
    } catch (error) {
      try {
        response.statusCode = HttpStatus.internalServerError;
        await _writeJson(response, {'ok': false, 'error': '$error'});
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>> _helloJson() async {
    final profiles = <Map<String, dynamic>>[];
    var active = '';
    var locked = <String>{};
    if (sl.isRegistered<ViewerProfileStore>()) {
      final store = sl<ViewerProfileStore>();
      active = store.activeId;
      final ids = store.profiles.map((p) => p.id).toList();
      if (sl.isRegistered<ProfileLockStore>()) {
        try {
          locked = await sl<ProfileLockStore>().lockedProfileIds(ids);
        } catch (_) {}
      }
      for (final p in store.profiles) {
        profiles.add({
          'id': p.id,
          'name': p.name,
          'locked': locked.contains(p.id),
        });
      }
    }
    return {
      'app': LanSyncPayload.app,
      'device': deviceName,
      'appVersion': kAppVersion,
      'profiles': profiles,
      'active': active,
    };
  }

  static Future<void> _writeJson(
    HttpResponse response,
    Map<String, dynamic> body,
  ) async {
    response.write(jsonEncode(body));
    await response.close();
  }

  static const int _maxBody = 64 * 1024 * 1024;

  static Future<Map<String, dynamic>> _readJson(HttpRequest request) async {
    // Check the declared size BEFORE allocating, then cap the fold as well:
    // a lying or chunked upload must not be able to exhaust the heap.
    final declared = request.contentLength;
    if (declared > _maxBody) {
      throw const LanSyncException('Слишком большой файл синхронизации');
    }
    final raw = await request.fold<List<int>>(<int>[], (a, chunk) {
      if (a.length + chunk.length > _maxBody) {
        throw const LanSyncException('Слишком большой файл синхронизации');
      }
      return a..addAll(chunk);
    });
    final decoded = jsonDecode(utf8.decode(raw));
    if (decoded is! Map) throw const LanSyncException('Пустые данные');
    return Map<String, dynamic>.from(decoded);
  }

  static Future<String> _lanAddress() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final addresses = [
        for (final i in interfaces)
          for (final a in i.addresses)
            if (_isPrivate(a.address)) a.address,
      ];
      if (addresses.isNotEmpty) {
        addresses.sort((a, b) {
          int weight(String ip) => ip.startsWith('192.168.')
              ? 0
              : ip.startsWith('10.')
              ? 1
              : 2;
          final byWeight = weight(a).compareTo(weight(b));
          return byWeight != 0 ? byWeight : a.compareTo(b);
        });
        return addresses.first;
      }
      if (interfaces.isNotEmpty && interfaces.first.addresses.isNotEmpty) {
        return interfaces.first.addresses.first.address;
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  static bool _isPrivate(String ip) =>
      ip.startsWith('192.168.') ||
      ip.startsWith('10.') ||
      RegExp(r'^172\.(1[6-9]|2[0-9]|3[01])\.').hasMatch(ip);
}

/// Client half: runs on the phone that scanned the QR.
class LanSyncClient {
  LanSyncClient(this.endpoint, {this.deviceName = 'Телефон'});

  final LanSyncEndpoint endpoint;

  /// Shown on the receiving TV in its "allow this phone?" prompt.
  final String deviceName;

  Future<LanSyncHello> hello() async {
    final json = await _get('/hello');
    if (json['app'] != LanSyncPayload.app) {
      throw const LanSyncException('Это не Hataru на другом устройстве');
    }
    return LanSyncHello.fromJson(json);
  }

  Future<void> push() async {
    await _post('/push', LanSyncPayload.build());
  }

  Future<Map<String, dynamic>> pull() => _get('/pull');

  Future<bool> unlock(String profileId) async {
    final json = await _post(
      '/unlock',
      {'profile': profileId, 'device': deviceName},
    );
    return json['ok'] == true;
  }

  Uri _uri(String path) => Uri.parse(
    '${endpoint.baseUrl}$path?t=${endpoint.token}',
  );

  Future<Map<String, dynamic>> _get(String path) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client.getUrl(_uri(path));
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      final raw = await response.fold<List<int>>(
        <int>[],
        (a, b) => a..addAll(b),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw LanSyncException(
          'Устройство ответило ${response.statusCode}',
        );
      }
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Map) throw const LanSyncException('Пустой ответ');
      return Map<String, dynamic>.from(decoded);
    } on LanSyncException {
      rethrow;
    } on SocketException {
      throw const LanSyncException(
        'Не удалось связаться с телевизором. Проверьте, что оба устройства '
        'в одной Wi-Fi сети и экран синхронизации на телевизоре открыт.',
      );
    } on TimeoutException {
      throw const LanSyncException('Телевизор не ответил вовремя');
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client.postUrl(_uri(path));
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
      final response = await request.close().timeout(
        const Duration(seconds: 60),
      );
      final raw = await response.fold<List<int>>(
        <int>[],
        (a, b) => a..addAll(b),
      );
      final decoded = raw.isEmpty ? const <String, dynamic>{} : jsonDecode(utf8.decode(raw));
      if (response.statusCode != HttpStatus.ok) {
        throw LanSyncException('Устройство ответило ${response.statusCode}');
      }
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      return const {};
    } on LanSyncException {
      rethrow;
    } on SocketException {
      throw const LanSyncException(
        'Не удалось связаться с телевизором. Проверьте Wi-Fi и экран '
        'синхронизации на телевизоре.',
      );
    } on TimeoutException {
      throw const LanSyncException('Телевизор не ответил вовремя');
    } finally {
      client.close(force: true);
    }
  }
}

String _randomToken() {
  final rnd = Random.secure();
  final bytes = List<int>.generate(16, (_) => rnd.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// For tests and logs: whether the current build can host a LAN endpoint.
bool get lanSyncSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
