import 'dart:convert';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import '../models/finance_models.dart';
import '../money/money_math.dart';

/// Password-protected AES-256-GCM + PBKDF2-HMAC-SHA256 backup service.
class BackupCryptoService {
  static const String envelopeFormat = 'finos-enc-v1';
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
    FinanceSnapshot snapshot,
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

  static Future<FinanceSnapshot> decryptSnapshot(
    String rawEnvelope,
    String passphrase,
  ) async {
    final decoded = jsonDecode(rawEnvelope) as Map<String, dynamic>;
    if (decoded['format'] != envelopeFormat) {
      throw const FormatException('Unsupported backup format');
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
    return FinanceSnapshot.fromJson(jsonMap);
  }

  static String exportTransactionsCsv(FinanceSnapshot snapshot) {
    final buf = StringBuffer(
      'date,account_id,type,category,merchant,currency,amount,source,note\n',
    );
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    for (final tx in snapshot.transactions) {
      final amount = tx.currency == CurrencyCode.idr
          ? tx.amountMinor.toString()
          : (tx.amountMinor / 100.0).toStringAsFixed(2);
      buf.writeln(
        '${tx.date.toIso8601String().substring(0, 10)},'
        '${esc(tx.accountId)},'
        '${tx.type.name},'
        '${esc(tx.category)},'
        '${esc(tx.merchant)},'
        '${tx.currency.name.toUpperCase()},'
        '$amount,'
        '${tx.source},'
        '${esc(tx.note)}',
      );
    }
    return buf.toString();
  }
}
