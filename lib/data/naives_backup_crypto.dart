import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import '../domain/models.dart';

/// Password-protected AES-256-GCM + PBKDF2-HMAC-SHA256 encrypted `.naives.enc` backup service.
class NaivesBackupCrypto {
  static const String envelopeFormat = 'naives-enc-v3';
  static const int _iterations = 100000;

  static List<int> _randomBytes(int length) {
    final rng = Random.secure();
    return List<int>.generate(length, (_) => rng.nextInt(256));
  }

  static Future<SecretKey> _deriveKey(
    String passphrase,
    List<int> salt,
    int iterations,
  ) {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
  }

  static Future<String> encryptSnapshot(
    NaivesLedgerSnapshot snapshot,
    String passphrase,
  ) async {
    if (passphrase.trim().length < 6) {
      throw ArgumentError('Passphrase must be at least 6 characters.');
    }
    final salt = _randomBytes(16);
    final nonce = _randomBytes(12);
    final key = await _deriveKey(passphrase, salt, _iterations);
    final aes = AesGcm.with256bits();
    final plaintext = utf8.encode(jsonEncode(snapshot.toJson()));

    final box = await aes.encrypt(
      plaintext,
      secretKey: key,
      nonce: nonce,
    );

    final envelope = {
      'format': envelopeFormat,
      'kdf': 'pbkdf2-hmac-sha256',
      'iter': _iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(nonce),
      'ciphertext': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    };
    return const JsonEncoder.withIndent('  ').convert(envelope);
  }

  static Future<NaivesLedgerSnapshot> decryptSnapshot(
    String rawEnvelope,
    String passphrase,
  ) async {
    final decoded = jsonDecode(rawEnvelope) as Map<String, dynamic>;
    if (decoded['format'] != envelopeFormat) {
      throw const FormatException('Unsupported backup format (expected naives-enc-v3)');
    }
    final iterations = (decoded['iter'] as num?)?.toInt() ?? _iterations;
    final salt = base64Decode(decoded['salt'] as String);
    final nonce = base64Decode(decoded['nonce'] as String);
    final cipherText = base64Decode(decoded['ciphertext'] as String);
    final macBytes = base64Decode(decoded['mac'] as String);

    final key = await _deriveKey(passphrase, salt, iterations);
    final aes = AesGcm.with256bits();
    final clearBytes = await aes.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
      secretKey: key,
    );

    final jsonMap = jsonDecode(utf8.decode(clearBytes)) as Map<String, dynamic>;
    return NaivesLedgerSnapshot.fromJson(jsonMap);
  }
}
