import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:cashflow/models/account_model.dart';
import 'package:cashflow/services/sync/live_sync_service.dart';
import 'package:cashflow/services/sync/sync_models.dart';
import 'package:cashflow/services/sync/sync_crypto.dart';
import 'package:cashflow/services/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A hand-rolled phone speaking the sync wire protocol, recording every raw
/// frame the host sends so tests can inspect what an eavesdropper would see.
class _Peer {
  _Peer._(this.ws, this.key, this.hello) {
    ws.listen((frame) {
      frames.add(frame.toString());
      _incoming.add(frame.toString());
    }, onDone: _incoming.close);
  }

  static Future<_Peer> pair(int port, String secret) async {
    // ignore: close_sinks, the _Peer owns it and tests close it.
    final ws = await WebSocket.connect('ws://127.0.0.1:$port');
    final salt = SyncCrypto.generateSalt();
    final key = await SyncCrypto.deriveKey(secret, salt);
    final hello = jsonEncode({
      'salt': base64Encode(salt),
      'box': SyncCrypto.encrypt(
        key,
        SyncMessage(type: 'auth', deviceName: 'Phone').toJson(),
      ),
    });
    ws.add(hello);
    return _Peer._(ws, key, hello);
  }

  final WebSocket ws;
  final Uint8List key;
  final String hello;
  final frames = <String>[];
  final _incoming = StreamController<String>();
  late final _queue = StreamIterator(_incoming.stream);

  Future<SyncMessage?> next() async => await _queue.moveNext()
      ? SyncMessage.fromJson(SyncCrypto.decrypt(key, _queue.current))
      : null;

  Future<SyncMessage> nextOfType(String type) async {
    while (true) {
      final msg = await next();
      if (msg == null) throw StateError('closed before $type');
      if (msg.type == type) return msg;
    }
  }
}

Future<void> _waitFor(bool Function() condition) async {
  while (!condition()) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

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

    for (final pairing in ['PIN', 'QR']) {
      test(
        '$pairing pairing: captured traffic has no readable data or secret',
        () async {
          await DatabaseHelper.instance.createAccount(
            Account(name: 'Secret Savings', balance: 98765.0, type: 'Bank'),
          );
          expect(await service.startHost(port: 0), isTrue);
          final secret = pairing == 'PIN'
              ? service.activePinNotifier.value!
              : SyncConnectionInfo.fromQrString(
                  service.activeQrPayloadNotifier.value!,
                )!.token;

          final peer = await _Peer.pair(
            service.activePortNotifier.value!,
            secret,
          );
          expect((await peer.next())!.type, equals('auth_ok'));
          final snapshot = await peer.nextOfType('snapshot');

          expect(snapshot.payload.toString(), contains('Secret Savings'));
          expect(peer.hello, isNot(contains(secret)));
          for (final frame in peer.frames) {
            expect(frame, isNot(contains('Secret Savings')));
            expect(frame, isNot(contains('98765')));
            expect(frame, isNot(contains('snapshot')));
          }
          await peer.ws.close();
        },
      );
    }

    test('a wrong PIN is disconnected without receiving anything', () async {
      expect(await service.startHost(port: 0), isTrue);
      final pin = service.activePinNotifier.value!;
      final wrongPin = pin == '111111' ? '222222' : '111111';

      final peer = await _Peer.pair(
        service.activePortNotifier.value!,
        wrongPin,
      );
      await peer.ws.done;

      expect(peer.ws.closeCode, equals(WebSocketStatus.policyViolation));
      expect(peer.frames, isEmpty);
      expect(service.isConnected, isFalse);
    });

    test(
      'a frame sealed with another key is rejected and disconnects',
      () async {
        expect(await service.startHost(port: 0), isTrue);
        final peer = await _Peer.pair(
          service.activePortNotifier.value!,
          service.activePinNotifier.value!,
        );
        expect((await peer.next())!.type, equals('auth_ok'));
        expect(service.isConnected, isTrue);

        final forgedKey = await SyncCrypto.deriveKey(
          '000000',
          SyncCrypto.generateSalt(),
        );
        peer.ws.add(
          SyncCrypto.encrypt(
            forgedKey,
            SyncMessage(
              type: 'request_snapshot',
              syncMode: 'force_replace',
            ).toJson(),
          ),
        );
        await peer.ws.done;
        await _waitFor(
          () => service.statusNotifier.value == SyncStatus.listening,
        );
        expect(service.isConnected, isFalse);
      },
    );

    test('client never sends the PIN over the network', () async {
      const pin = '482913';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final hostSaw = Completer<(String, String)>();
      server.listen((request) async {
        // ignore: close_sinks, server.close(force: true) closes it.
        final ws = await WebSocketTransformer.upgrade(request);
        final hello = (await ws.first).toString();
        final map = jsonDecode(hello) as Map<String, dynamic>;
        final key = await SyncCrypto.deriveKey(pin, base64Decode(map['salt']));
        hostSaw.complete((
          '${request.uri}$hello',
          SyncCrypto.decrypt(key, map['box'] as String),
        ));
      });

      expect(
        await service.connectWithPin(
          host: '127.0.0.1',
          port: server.port,
          pin: pin,
        ),
        isTrue,
      );
      final (wire, auth) = await hostSaw.future;
      expect(wire, isNot(contains(pin)));
      expect(SyncMessage.fromJson(auth).type, equals('auth'));
      await server.close(force: true);
    });

    test('client disconnects when the host replies with another key', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final impostorKey = await SyncCrypto.deriveKey(
          '999999',
          SyncCrypto.generateSalt(),
        );
        // ignore: close_sinks, server.close(force: true) closes it.
        final ws = await WebSocketTransformer.upgrade(request);
        await ws.first;
        ws.add(
          SyncCrypto.encrypt(
            impostorKey,
            SyncMessage(type: 'auth_ok').toJson(),
          ),
        );
      });

      await service.connectWithPin(
        host: '127.0.0.1',
        port: server.port,
        pin: '482913',
      );
      await _waitFor(() => service.statusNotifier.value == SyncStatus.error);
      expect(service.isConnected, isFalse);
      await server.close(force: true);
    });

    test('a rate-limited client is told it made too many attempts', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final ws = await WebSocketTransformer.upgrade(request);
        await ws.close(WebSocketStatus.policyViolation, 'Rate limited');
      });

      await service.connectWithPin(
        host: '127.0.0.1',
        port: server.port,
        pin: '482913',
      );
      await _waitFor(() => service.statusNotifier.value == SyncStatus.error);
      expect(
        service.statusMessageNotifier.value,
        contains('Too many failed attempts'),
      );
      await server.close(force: true);
    });

    test('parallel wrong-PIN hellos get only three guesses in total', () async {
      expect(await service.startHost(port: 0), isTrue);
      final port = service.activePortNotifier.value!;
      final pin = service.activePinNotifier.value!;
      final wrongPin = pin == '111111' ? '222222' : '111111';

      final peers = await Future.wait(
        List.generate(6, (_) => _Peer.pair(port, wrongPin)),
      );
      await Future.wait(peers.map((p) => p.ws.done));

      final reasons = peers.map((p) => p.ws.closeReason).toList();
      expect(reasons.where((r) => r == 'Unauthorized'), hasLength(3));
      expect(reasons.where((r) => r == 'Rate limited'), hasLength(3));
    });

    test('a mid-session Bad key close is a drop, not a PIN failure', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final ws = await WebSocketTransformer.upgrade(request);
        await ws.close(WebSocketStatus.policyViolation, 'Bad key');
      });

      await service.connectWithPin(
        host: '127.0.0.1',
        port: server.port,
        pin: '482913',
      );
      await _waitFor(
        () => service.statusNotifier.value == SyncStatus.disconnected,
      );
      expect(service.statusMessageNotifier.value, 'Peer disconnected');
      await server.close(force: true);
    });

    test('host refuses a second device while one is connected', () async {
      expect(await service.startHost(port: 0), isTrue);
      final port = service.activePortNotifier.value!;
      final pin = service.activePinNotifier.value!;

      final first = await _Peer.pair(port, pin);
      expect((await first.next())!.type, equals('auth_ok'));
      expect(service.isConnected, isTrue);

      final second = await _Peer.pair(port, pin);
      final refusal = (await second.next())!;
      expect(refusal.type, equals('host_busy'));
      expect(refusal.payload, contains('already connected'));
      expect(await second.next(), isNull);
      expect(second.ws.closeCode, equals(WebSocketStatus.policyViolation));
      expect(service.isConnected, isTrue);

      // After the first device leaves, a new device can connect.
      await first.ws.close();
      await _waitFor(
        () => service.statusNotifier.value == SyncStatus.listening,
      );
      final third = await _Peer.pair(port, pin);
      expect((await third.next())!.type, equals('auth_ok'));
      await third.ws.close();
    });
  });
}
