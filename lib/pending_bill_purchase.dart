import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PendingBillPurchase {
  PendingBillPurchase._();

  static const _storage = FlutterSecureStorage();

  static String _key(int userId, String service) =>
      'pending_bill_purchase_${userId}_$service';

  static Future<Set<String>> references(int userId, String service) async {
    final key = _key(userId, service);
    final entries = await _storage.readAll();
    return {
      for (final entry in entries.entries)
        if (entry.key == key || entry.key.startsWith('$key:')) entry.value,
    };
  }

  static Future<void> save(int userId, String service, String reference) =>
      _storage.write(
        key: '${_key(userId, service)}:$reference',
        value: reference,
      );

  static Future<void> clear(
    int userId,
    String service,
    String reference,
  ) async {
    final key = _key(userId, service);
    await _storage.delete(key: '$key:$reference');
    if (await _storage.read(key: key) == reference) {
      await _storage.delete(key: key);
    }
  }
}
