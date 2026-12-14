import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Stores a TongoPay session only when the customer opts into device unlock.
/// The OS-protected storage encrypts the bearer token at rest.
class DeviceSession {
  DeviceSession._();

  static const _storage = FlutterSecureStorage();
  static const _tokenKey = 'device_unlock_access_token';

  static Future<void> save(String token) =>
      _storage.write(key: _tokenKey, value: token);

  static Future<String?> read() => _storage.read(key: _tokenKey);

  static Future<void> clear() => _storage.delete(key: _tokenKey);

  static const _passcodeOnlyKey = 'quick_unlock_passcode_only';

  static Future<bool> passcodeOnly() async =>
      await _storage.read(key: _passcodeOnlyKey) == 'true';

  static Future<void> setPasscodeOnly(bool enabled) =>
      _storage.write(key: _passcodeOnlyKey, value: enabled.toString());

  static Future<bool> authenticate() async {
    if (await passcodeOnly()) return false;
    final auth = LocalAuthentication();
    if (!await auth.isDeviceSupported()) return false;
    return auth.authenticate(
      localizedReason: 'Unlock TongoPay securely',
      biometricOnly: false,
    );
  }
}
