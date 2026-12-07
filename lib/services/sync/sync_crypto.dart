import 'dart:math';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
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
  static Uint8List deriveKey(String secret, Uint8List salt) {
    final kdf = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, 100000, 32));
    return kdf.process(Uint8List.fromList(utf8.encode(secret)));
  }

  /// AES-256-GCM: returns base64(nonce || ciphertext || tag).
  static String encrypt(Uint8List key, String plaintext) {
    final nonce = _randomBytes(12);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(true, AEADParameters(KeyParameter(key), 128, nonce, Uint8List(0)));
    final sealed = cipher.process(Uint8List.fromList(utf8.encode(plaintext)));
    return base64Encode([...nonce, ...sealed]);
  }

  /// Throws if the key is wrong or the message was altered.
  static String decrypt(Uint8List key, String box) {
    final bytes = base64Decode(box);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        false,
        AEADParameters(
          KeyParameter(key),
          128,
          bytes.sublist(0, 12),
          Uint8List(0),
        ),
      );
    return utf8.decode(cipher.process(bytes.sublist(12)));
  }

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
