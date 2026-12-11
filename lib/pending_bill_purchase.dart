import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps an unresolved bill reference available after the purchase screen or
/// app is closed, so a retry cannot silently become a second transaction.
class PendingBillPurchase {
  PendingBillPurchase._();

  static const _storage = FlutterSecureStorage();

  static String _key(int userId, String service) =>
      'pending_bill_purchase_${userId}_$service';

  static Future<String?> read(int userId, String service) =>
      _storage.read(key: _key(userId, service));

  static Future<void> save(int userId, String service, String reference) =>
      _storage.write(key: _key(userId, service), value: reference);

  static Future<void> clear(int userId, String service) =>
      _storage.delete(key: _key(userId, service));
}
