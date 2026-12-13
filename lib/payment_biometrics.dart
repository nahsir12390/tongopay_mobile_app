import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PaymentBiometrics {
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions.biometric(
      storageNamespace: 'tongopay_payment_pin',
      enforceBiometrics: true,
      requireBiometricsPerOperation: true,
      biometricType: AndroidBiometricType.strongBiometricOnly,
      biometricPromptTitle: 'Approve TongoPay payment',
    ),
  );

  static String _key(int owner) => 'payment_pin_$owner';

  static Future<bool> enabled(int owner) =>
      _storage.containsKey(key: _key(owner));

  static Future<void> enable(int owner, String pin) =>
      _storage.write(key: _key(owner), value: pin);

  static Future<String?> authorize(int owner) =>
      _storage.read(key: _key(owner));

  static Future<void> disable(int owner) => _storage.delete(key: _key(owner));
}
