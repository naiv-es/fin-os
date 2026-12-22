import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

abstract class SecurityVault {
  Future<bool> isBiometricAvailable();
  Future<bool> authenticateUser({String reason});
  Future<String?> readOcrApiKey();
  Future<void> writeOcrApiKey(String key);
  Future<void> deleteOcrApiKey();
}

class DeviceSecurityVault implements SecurityVault {
  DeviceSecurityVault({
    LocalAuthentication? localAuth,
    FlutterSecureStorage? storage,
  })  : _auth = localAuth ?? LocalAuthentication(),
        _storage = storage ?? const FlutterSecureStorage();

  static const String _ocrKeyName = 'finos_byok_ocr_api_key';

  final LocalAuthentication _auth;
  final FlutterSecureStorage _storage;

  @override
  Future<bool> isBiometricAvailable() async {
    if (kIsWeb) return false;
    try {
      final canCheck = await _auth.canCheckBiometrics;
      final supported = await _auth.isDeviceSupported();
      return canCheck || supported;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticateUser({
    String reason = 'Unlock FinOS with biometrics or device screen lock',
  }) async {
    if (kIsWeb) return true;
    try {
      final available = await isBiometricAvailable();
      if (!available) return true;
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
      );
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> readOcrApiKey() async {
    try {
      return await _storage.read(key: _ocrKeyName);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeOcrApiKey(String key) async {
    await _storage.write(key: _ocrKeyName, value: key.trim());
  }

  @override
  Future<void> deleteOcrApiKey() async {
    await _storage.delete(key: _ocrKeyName);
  }
}

class InMemorySecurityVault implements SecurityVault {
  String? _ocrKey;
  bool shouldAuthenticate = true;

  @override
  Future<bool> isBiometricAvailable() async => true;

  @override
  Future<bool> authenticateUser({String reason = ''}) async =>
      shouldAuthenticate;

  @override
  Future<String?> readOcrApiKey() async => _ocrKey;

  @override
  Future<void> writeOcrApiKey(String key) async {
    _ocrKey = key.trim();
  }

  @override
  Future<void> deleteOcrApiKey() async {
    _ocrKey = null;
  }
}
