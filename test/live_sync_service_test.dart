import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:cashflow/services/sync/live_sync_service.dart';
import 'package:cashflow/services/sync/sync_models.dart';
import 'package:cashflow/services/sync/sync_crypto.dart';
import 'package:cashflow/services/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  databaseFactory = databaseFactoryFfi;
  DatabaseHelper.setTestDatabaseName(inMemoryDatabasePath);

  group('LiveSyncService Tests', () {
    late LiveSyncService service;

    setUp(() {
      service = LiveSyncService.instance;
    });

    tearDown(() async {
      await service.disconnect();
    });

    test('initial state is disconnected', () {
      expect(service.statusNotifier.value, equals(SyncStatus.disconnected));
      expect(service.isConnected, isFalse);
    });

    test('disconnect resets notifiers cleanly', () async {
      await service.disconnect();

      expect(service.statusNotifier.value, equals(SyncStatus.disconnected));
      expect(service.roleNotifier.value, isNull);
      expect(service.peerDeviceNameNotifier.value, isNull);
      expect(service.activePinNotifier.value, isNull);
      expect(service.activeQrPayloadNotifier.value, isNull);
    });

    test('direct socket handshake authentication over loopback', () async {
      final token = SyncCrypto.generateSessionToken();

      // Bind a test server to an ephemeral port
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = server.port;

      bool authenticated = false;
      server.listen((HttpRequest request) async {
        if (WebSocketTransformer.isUpgradeRequest(request)) {
          final queryToken = request.uri.queryParameters['token'];
          if (queryToken != null &&
              SyncCrypto.constantTimeEquals(queryToken, token)) {
            authenticated = true;
          }
          final ws = await WebSocketTransformer.upgrade(request);
          ws.add(SyncMessage(type: 'auth_ok').toJson());
          await ws.close();
        }
      });

      // Connect test client
      final client = await WebSocket.connect(
        'ws://127.0.0.1:$port?token=$token',
      );
      final firstMsg = await client.first;
      final parsed = SyncMessage.fromJson(firstMsg.toString());

      expect(authenticated, isTrue);
      expect(parsed.type, equals('auth_ok'));

      await client.close();
      await server.close(force: true);
    });

    test('host refuses a second device while one is connected', () async {
      expect(await service.startHost(port: 0), isTrue);
      final port = service.activePortNotifier.value!;
      final pin = service.activePinNotifier.value!;

      Future<WebSocket> connectWithPin() async {
        final ws = await WebSocket.connect('ws://127.0.0.1:$port');
        ws.add(
          SyncMessage(type: 'auth', token: pin, deviceName: 'Phone').toJson(),
        );
        return ws;
      }

      final first = await connectWithPin();
      final firstMessages = first.asBroadcastStream();
      final firstReply = SyncMessage.fromJson(
        (await firstMessages.first).toString(),
      );
      expect(firstReply.type, equals('auth_ok'));
      expect(service.isConnected, isTrue);

      final second = await connectWithPin();
      final secondMessages = await second.toList();
      expect(secondMessages, hasLength(1));
      final refusal = SyncMessage.fromJson(secondMessages.single.toString());
      expect(refusal.type, equals('host_busy'));
      expect(refusal.payload, contains('already connected'));
      expect(second.closeCode, equals(WebSocketStatus.policyViolation));
      expect(service.isConnected, isTrue);
      await second.close();

      // After the first device leaves, a new device can connect.
      await first.close();
      await firstMessages.drain<void>();
      while (service.statusNotifier.value != SyncStatus.listening) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final third = await connectWithPin();
      final thirdReply = SyncMessage.fromJson((await third.first).toString());
      expect(thirdReply.type, equals('auth_ok'));
      await third.close();
    });
  });
}
