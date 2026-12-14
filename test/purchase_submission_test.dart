import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tongopay_mobile/api.dart';
import 'package:tongopay_mobile/pending_bill_purchase.dart';
import 'package:tongopay_mobile/purchase_submission.dart';
import 'package:tongopay_mobile/wallet_payment_page.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final service in ['airtime', 'data', 'electricity', 'cable']) {
    for (final status in ['successful', 'failed', 'pending']) {
      test('$service keeps authoritative $status', () async {
        final api = _Api({'reference': 'first', 'status': status});
        expect((await _submit(api, service))['status'], status);
        expect(api.calls, ['POST purchases/$service']);
        expect(
          await PendingBillPurchase.references(1, service),
          status == 'pending' ? {'first'} : isEmpty,
        );
      });
    }

    test(
      '$service timeout recovers from a read without another POST',
      () async {
        final api = _Api(
          null,
          lookup: {
            'found': true,
            'reference': 'first',
            'status': 'successful',
            'provider_token': 'fixture',
          },
        );
        final response = await _submit(api, service);
        expect(response['status'], 'successful');
        expect(response['provider_token'], 'fixture');
        expect(api.calls, ['POST purchases/$service', 'GET purchases/first']);
      },
    );
  }

  test(
    'malformed and interrupted responses remain independently recoverable',
    () async {
      final api = _Api({'status': 'successful'});
      expect((await _submit(api, 'data'))['status'], 'unknown');
      expect(
        (await _submit(api, 'data', reference: 'second'))['status'],
        'unknown',
      );
      api.post = {'reference': 'third', 'status': 'successful'};
      expect(
        (await _submit(api, 'data', reference: 'third'))['status'],
        'successful',
      );
      expect(await PendingBillPurchase.references(1, 'data'), {
        'first',
        'second',
      });
      await PendingBillPurchase.clear(1, 'data', 'first');
      expect(await PendingBillPurchase.references(1, 'data'), {'second'});
    },
  );

  test(
    'wallet validation rejection surfaces without inventing a transaction',
    () async {
      final api = _Api(
        null,
      )..failure = const ApiFailure('Insufficient wallet balance', status: 422);
      await expectLater(_submit(api, 'airtime'), throwsA(isA<ApiFailure>()));
      expect(api.calls, ['POST purchases/airtime']);
      expect(await PendingBillPurchase.references(1, 'airtime'), isEmpty);
    },
  );

  testWidgets('Pay stays on authorization while the request is in flight', (
    tester,
  ) async {
    final response = Completer<Map<String, dynamic>>();
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => WalletPaymentPage(
                      recipient: '08000000000',
                      bundle: 'Fixture',
                      total: 5000,
                      owner: null,
                      submit: (_) {
                        count++;
                        return response.future;
                      },
                    ),
                  ),
                ),
                child: const Text('Open payment'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Open payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open numeric keypad'));
    await tester.pumpAndSettle();
    for (final digit in ['1', '2', '3', '4']) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    final pay = find.widgetWithText(FilledButton, 'Pay ${formatNaira(5000)}');
    await tester.ensureVisible(pay);
    await tester.tap(pay);
    await tester.tap(pay);
    await tester.pump();
    expect(count, 1);
    expect(find.text('Pay for data'), findsOneWidget);
    expect(find.text('Processing transaction'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Pay for data'), findsOneWidget);
    response.complete({'status': 'successful'});
    await tester.pumpAndSettle();
    expect(find.text('Open payment'), findsOneWidget);
  });
}

Future<Map<String, dynamic>> _submit(
  _Api api,
  String service, {
  String reference = 'first',
}) => submitPurchase(
  api: api,
  token: 'test',
  owner: 1,
  service: service,
  reference: reference,
  body: const {},
  details: const {},
);

class _Api extends TongoPayApi {
  _Api(this.post, {this.lookup});

  Map<String, dynamic>? post;
  final Map<String, dynamic>? lookup;
  ApiFailure failure = const ApiFailure('Connection interrupted');
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    String? token,
    Map<String, String>? body,
    bool bypassCache = false,
  }) async {
    calls.add('$method $path');
    if (method == 'POST') return post ?? (throw failure);
    return lookup ?? {'found': false};
  }
}
