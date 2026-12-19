import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Device authentication gates an existing session; it never creates one.
class BiometricLock {
  static const _enabledKey = 'notiq.biometric.lock.enabled.v1';
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  final LocalAuthentication _auth = LocalAuthentication();

  Future<bool> isEnabled() async =>
      (await _storage.read(key: _enabledKey)) == 'true';

  Future<bool> canEnable() async =>
      await _auth.isDeviceSupported() && await _auth.canCheckBiometrics;

  Future<bool> unlock() async {
    if (!await canEnable()) return false;
    try {
      return await _auth.authenticate(
        localizedReason: 'Unlock your Notiq workspace',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  Future<bool> enable() async {
    if (!await unlock()) return false;
    await _storage.write(key: _enabledKey, value: 'true');
    return true;
  }

  Future<void> disable() => _storage.delete(key: _enabledKey);
}
