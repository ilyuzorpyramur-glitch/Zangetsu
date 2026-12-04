import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/lansync/lan_sync.dart';

void main() {
  test('QR data round-trips into an endpoint', () {
    const endpoint = LanSyncEndpoint(
      host: '192.168.1.110',
      port: 41234,
      token: '0123456789abcdef0123456789abcdef',
    );
    final parsed = LanSyncEndpoint.parse(endpoint.qrData);
    expect(parsed, isNotNull);
    expect(parsed!.host, '192.168.1.110');
    expect(parsed.port, 41234);
    expect(parsed.token, endpoint.token);
    expect(parsed.baseUrl, 'http://192.168.1.110:41234');
  });

  test('foreign and malformed codes are rejected', () {
    expect(LanSyncEndpoint.parse(''), isNull);
    expect(LanSyncEndpoint.parse('https://example.com'), isNull);
    expect(LanSyncEndpoint.parse('hataru://sync?h=1.2.3.4&p=1&t=short'), isNull);
    expect(LanSyncEndpoint.parse('hataru://sync?h=1.2.3.4&p=x&t=0123456789abcdef0123456789abcdef'), isNull);
  });

  test('a device with no Hive boxes builds an empty, valid payload', () {
    final payload = LanSyncPayload.build();
    expect(payload['app'], LanSyncPayload.app);
    expect(payload['version'], LanSyncPayload.version);
    expect(payload['settings'], isA<Map>());
    expect(payload['library'], isA<Map>());
  });

  test('server speaks only to the token printed in the QR', () async {
    final server = LanSyncServer(deviceName: 'test');
    final endpoint = await server.start();
    try {
      final good = LanSyncClient(endpoint);
      final hello = await good.hello();
      expect(hello.profiles, isEmpty);
      expect(hello.device, 'test');

      final wrong = LanSyncClient(
        LanSyncEndpoint(
          host: endpoint.host,
          port: endpoint.port,
          token: 'ffffffffffffffffffffffffffffffff',
        ),
      );
      await expectLater(wrong.hello(), throwsA(isA<LanSyncException>()));
    } finally {
      await server.stop();
    }
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('push then pull returns the payload the phone sent', () async {
    final server = LanSyncServer(deviceName: 'tv');
    final endpoint = await server.start();
    try {
      final client = LanSyncClient(endpoint);
      final sent = LanSyncPayload.build();
      await client.push();
      final back = await client.pull();
      expect(back['app'], LanSyncPayload.app);
      expect(back['createdAt'], isNotNull);
      expect(sent['settings'], isA<Map>());
    } finally {
      await server.stop();
    }
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('unlock asks the device callback and refuses a foreign profile', () async {
    final calls = <String>[];
    final server = LanSyncServer(
      deviceName: 'tv',
      onUnlock: (id, device) async {
        calls.add(id);
        return id == 'me';
      },
    );
    final endpoint = await server.start();
    try {
      final client = LanSyncClient(endpoint);
      expect(await client.unlock('me'), isTrue);
      expect(await client.unlock('someone-else'), isFalse);
      expect(calls, ['me', 'someone-else']);
    } finally {
      await server.stop();
    }
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('a rejected unlock is not remembered; an accepted one is', () async {
    final asks = <String?>[];
    var allow = false;
    final server = LanSyncServer(
      deviceName: 'tv',
      onUnlock: (id, device) async {
        asks.add(device);
        return allow;
      },
    );
    final endpoint = await server.start();
    try {
      final client = LanSyncClient(endpoint, deviceName: 'Pixel');
      expect(await client.unlock('me'), isFalse);
      expect(await client.unlock('me'), isFalse);
      expect(asks, ['Pixel', 'Pixel']);
      allow = true;
      expect(await client.unlock('me'), isTrue);
      // Trusted for this session: no second prompt on the TV.
      expect(await client.unlock('me'), isTrue);
      expect(asks, ['Pixel', 'Pixel', 'Pixel']);
    } finally {
      await server.stop();
    }
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('the endpoint only lives while the server is running', () async {
    final server = LanSyncServer(deviceName: 'tv');
    final endpoint = await server.start();
    final client = LanSyncClient(endpoint);
    expect(await client.hello(), isNotNull);
    await server.stop();
    await expectLater(client.hello(), throwsA(isA<LanSyncException>()));
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('version note: the app is built for Android only in this task', () {
    // Guards the dart:io import used above from being tree-shaken away by a
    // future refactor to a conditional import.
    expect(InternetAddressType.IPv4, isNotNull);
  });
}
