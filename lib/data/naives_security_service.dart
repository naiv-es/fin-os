import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// OS Keystore / Keychain secret storage & biometric lock manager.
class NaivesSecurityService {
  NaivesSecurityService({
    FlutterSecureStorage? storage,
    LocalAuthentication? localAuth,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _localAuth = localAuth ?? LocalAuthentication();

  static const String _ocrApiKeyKey = 'naives_byok_ocr_api_key';
  static const String _syncEndpointKey = 'naives_household_sync_endpoint';
  static const String _syncPassphraseKey = 'naives_household_sync_passphrase';

  final FlutterSecureStorage _storage;
  final LocalAuthentication _localAuth;

  Future<String?> readOcrApiKey() async {
    try {
      return await _storage.read(key: _ocrApiKeyKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveOcrApiKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await _storage.delete(key: _ocrApiKeyKey);
    } else {
      await _storage.write(key: _ocrApiKeyKey, value: trimmed);
    }
  }

  Future<String?> readSyncEndpoint() async {
    try {
      return await _storage.read(key: _syncEndpointKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSyncEndpoint(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      await _storage.delete(key: _syncEndpointKey);
    } else {
      await _storage.write(key: _syncEndpointKey, value: trimmed);
    }
  }

  Future<String?> readSyncPassphrase() async {
    try {
      return await _storage.read(key: _syncPassphraseKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSyncPassphrase(String secret) async {
    final trimmed = secret.trim();
    if (trimmed.isEmpty) {
      await _storage.delete(key: _syncPassphraseKey);
    } else {
      await _storage.write(key: _syncPassphraseKey, value: trimmed);
    }
  }

  Future<bool> isBiometricSupported() async {
    try {
      return await _localAuth.isDeviceSupported() ||
          await _localAuth.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateBiometric() async {
    try {
      final supported = await isBiometricSupported();
      if (!supported) return true;
      return await _localAuth.authenticate(
        localizedReason: 'Unlock Naives Accountant books',
      );
    } catch (_) {
      return false;
    }
  }
}
