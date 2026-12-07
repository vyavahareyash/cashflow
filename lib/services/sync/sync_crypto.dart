import 'dart:math';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:pointycastle/export.dart' hide Digest;

class SyncCrypto {
  static final Random _secureRandom = Random.secure();

  /// Generates a cryptographically secure URL-safe session token
  static String generateSessionToken([int length = 32]) {
    final values = List<int>.generate(
      length,
      (i) => _secureRandom.nextInt(256),
    );
    return base64UrlEncode(values).replaceAll('=', '');
  }

  /// Generates a human-friendly 6-digit PIN
  static String generatePin() {
    final pinNumber = _secureRandom.nextInt(900000) + 100000;
    return pinNumber.toString();
  }

  /// Computes a fast SHA-256 fingerprint from a string
  static String computeFingerprint(String input) {
    final bytes = utf8.encode(input);
    final digest = sha256.convert(bytes);
    return digest.toString().substring(0, 8).toUpperCase();
  }

  static Uint8List _randomBytes(int length) => Uint8List.fromList(
    List<int>.generate(length, (_) => _secureRandom.nextInt(256)),
  );

  /// Random per-connection salt; sent in the clear, it only makes keys unique.
  static Uint8List generateSalt() => _randomBytes(16);

  /// AES-256 key from the pairing secret (QR session token or PIN), so the
  /// secret itself never goes over the network.
  // shortcut: a 6-digit PIN key can still be brute-forced offline from
  // captured traffic (1M guesses x 100k rounds); move to a PAKE if that matters.
  // 100k PBKDF2 rounds would freeze frames on the UI isolate, so run elsewhere.
  static Future<Uint8List> deriveKey(String secret, Uint8List salt) =>
      compute(_pbkdf2, (secret, salt));

  static Uint8List _pbkdf2((String, Uint8List) args) {
    final (secret, salt) = args;
    final kdf = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, 100000, 32));
    return kdf.process(Uint8List.fromList(utf8.encode(secret)));
  }

  /// AES-256-GCM: returns base64(nonce || ciphertext || tag).
  static String encrypt(Uint8List key, String plaintext) {
    final nonce = _randomBytes(12);
    final sealed = _gcm(
      true,
      key,
      nonce,
    ).process(Uint8List.fromList(utf8.encode(plaintext)));
    return base64Encode([...nonce, ...sealed]);
  }

  /// Throws if the key is wrong or the message was altered.
  static String decrypt(Uint8List key, String box) {
    final bytes = base64Decode(box);
    final cipher = _gcm(false, key, bytes.sublist(0, 12));
    return utf8.decode(cipher.process(bytes.sublist(12)));
  }

  /// Pure-Dart GCM over a whole-database snapshot would freeze frames, so
  /// large payloads are sealed and opened on another isolate.
  static Future<String> encryptInBackground(Uint8List key, String plaintext) =>
      compute(_encryptArgs, (key, plaintext));

  static Future<String> decryptInBackground(Uint8List key, String box) async =>
      box.length < _backgroundThreshold
      ? decrypt(key, box)
      : compute(_decryptArgs, (key, box));

  static const _backgroundThreshold = 64 * 1024;
  static String _encryptArgs((Uint8List, String) a) => encrypt(a.$1, a.$2);
  static String _decryptArgs((Uint8List, String) a) => decrypt(a.$1, a.$2);

  static GCMBlockCipher _gcm(bool forEncryption, Uint8List key, Uint8List iv) =>
      GCMBlockCipher(AESEngine())..init(
        forEncryption,
        AEADParameters(KeyParameter(key), 128, iv, Uint8List(0)),
      );

  /// Validates constant-time string equality to prevent timing attacks
  static bool constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    int result = 0;
    for (int i = 0; i < a.length; i++) {
      result |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return result == 0;
  }
}
