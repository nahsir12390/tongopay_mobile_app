import 'api.dart';
import 'pending_bill_purchase.dart';

bool hasPurchaseStatus(Map<String, dynamic> item) =>
    const {'successful', 'failed', 'pending'}.contains(item['status']);

Future<Map<String, dynamic>> submitPurchase({
  required TongoPayApi api,
  required String token,
  required int? owner,
  required String service,
  required String reference,
  required Map<String, String> body,
  required Map<String, dynamic> details,
}) async {
  if (owner != null) {
    await PendingBillPurchase.save(owner, service, reference);
  }
  Map<String, dynamic>? verified;
  try {
    final result = await api.send(
      'POST',
      'purchases/$service',
      token: token,
      body: {...body, 'reference': reference},
    );
    if (result['reference'] == reference && hasPurchaseStatus(result)) {
      verified = result;
    }
  } on ApiFailure catch (failure) {
    if (const {401, 403, 422, 429}.contains(failure.status)) {
      if (owner != null) {
        await PendingBillPurchase.clear(owner, service, reference);
      }
      rethrow;
    }
  }

  if (verified == null) {
    try {
      final status = await api.send(
        'GET',
        'purchases/$reference',
        token: token,
      );
      if (status['found'] == true &&
          status['reference'] == reference &&
          hasPurchaseStatus(status)) {
        verified = status;
      }
    } on ApiFailure {
      // The saved reference can be checked again without submitting a purchase.
    }
  }

  if (owner != null &&
      const {'successful', 'failed'}.contains(verified?['status'])) {
    try {
      await PendingBillPurchase.clear(owner, service, reference);
    } on Exception {
      // Local storage cleanup must not hide an authoritative outcome.
    }
  }
  return {
    ...details,
    'status': 'unknown',
    ...?verified,
    'kind': 'purchase',
    'service': service,
    'reference': reference,
  };
}
