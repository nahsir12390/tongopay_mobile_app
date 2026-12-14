import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tongopay_mobile/account.dart';
import 'package:tongopay_mobile/api.dart';
import 'package:tongopay_mobile/app_theme.dart';
import 'package:tongopay_mobile/app_components.dart';
import 'package:tongopay_mobile/dashboard.dart';
import 'package:tongopay_mobile/transactions.dart';
import 'package:tongopay_mobile/wallet_funding.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets(
    'funding displays bank details and quick amounts at phone width',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _app(
          WalletFundingScreen(
            api: _FundingApi()..includeSecondBank = true,
            token: 'test-token',
            userId: 42,
            balance: null,
            onViewActivity: () {},
            onWalletUpdated: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fixture Bank'), findsOneWidget);
      expect(find.text('0012345678'), findsOneWidget);
      final more = find.text('More bank accounts');
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('0098765432'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('0098765432'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('₦2,000'),
        160,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.drag(find.byType(ListView).first, const Offset(0, -120));
      await tester.pumpAndSettle();
      await tester.tap(find.text('₦2,000'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        '2000',
      );
    },
  );

  testWidgets(
    'funding shows the server quote and only credits after verification',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _FundingApi();
      var walletRefreshes = 0;
      await tester.pumpWidget(
        _app(
          WalletFundingScreen(
            api: api,
            token: 'test-token',
            userId: 42,
            balance: 12345,
            onViewActivity: () {},
            onWalletUpdated: () async {
              walletRefreshes++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Paystack'), findsOneWidget);
      expect(find.text('Monnify'), findsNothing);
      await tester.enterText(find.byType(TextField), '1000.25');
      await tester.scrollUntilVisible(
        find.text('Review funding'),
        180,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.text('Review funding'));
      await tester.tap(find.text('Review funding'));
      await tester.pumpAndSettle();
      expect(api.initializations, 1);
      expect(find.text('₦1,000.25'), findsNWidgets(2));
      expect(find.text('Total payable'), findsOneWidget);
      expect(find.text('Funding amount'), findsOneWidget);
      expect(find.text('₦15.00'), findsOneWidget);
      expect(find.text('₦985.25'), findsOneWidget);
      expect(find.text('Continue to secure checkout'), findsOneWidget);
      expect(walletRefreshes, 0);

      await tester.tap(find.text('Check status'));
      await tester.pumpAndSettle();
      expect(find.text('Awaiting confirmation'), findsOneWidget);
      expect(find.text('Review funding'), findsNothing);
      await tester.ensureVisible(find.text('Check status'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check status'));
      await tester.pumpAndSettle();
      expect(find.text('Wallet funded!'), findsOneWidget);
      expect(find.text('₦1,108.70'), findsOneWidget);
      expect(walletRefreshes, 2);
      expect(
        await const FlutterSecureStorage().read(
          key: 'pending_wallet_funding_42',
        ),
        isNull,
      );
    },
  );

  testWidgets(
    'restored checkout with an untrusted URL can still be reconciled',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        'pending_wallet_funding_42': jsonEncode({
          'reference': 'TNG-test-funding',
          'checkout_url': 'https://paystack.com.evil.invalid/checkout',
          'wallet_amount': 98525,
          'funding_fee': 1500,
          'payable_amount': 100025,
          'gateway': 'paystack',
        }),
      });
      final api = _FundingApi();
      await tester.pumpWidget(
        _app(
          WalletFundingScreen(
            api: api,
            token: 'test-token',
            userId: 42,
            balance: 12345,
            onViewActivity: () {},
            onWalletUpdated: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Payment in progress'), findsOneWidget);
      expect(find.text('Resume checkout'), findsNothing);
      expect(find.text('Check status'), findsOneWidget);
      expect(find.text('Copy reference'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(api.initializations, 0);
    },
  );

  testWidgets(
    'activity preserves pagination and indicates stale history on error',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _ActivityApi();
      Transaction? opened;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: ActivityPage(
              api: api,
              token: 'test-token',
              onOpen: (item) => opened = item,
              onBrowse: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (widget) => widget is StatusLabel && widget.status == 'failed',
        ),
        findsOneWidget,
      );
      expect(find.text('+₦1,000.00'), findsNothing);
      expect(find.text('₦1,000.00'), findsOneWidget);
      await tester.tap(find.text('Wallet funding'));
      expect(opened?['reference'], 'TNG-failed');
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not update transactions. Showing saved results.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('−₦250.50'), findsOneWidget);
      expect(api.cursorAttempts, 2);
    },
  );

  for (final width in [320.0, 360.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets(
        'dashboard and account render at ${width.toInt()} dp, ${scale}x text',
        (tester) async {
          await tester.binding.setSurfaceSize(Size(width, 840));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.pumpWidget(
            _app(
              Scaffold(
                body: Dashboard(
                  onSelectTab: (_) {},
                  username: 'customer_with_a_long_username',
                  balance: 99999999999,
                  balanceVisible: true,
                  onToggleBalance: () {},
                  onAddMoney: () {},
                  onRefresh: () async {},
                  onOpenTransaction: (_) {},
                  recentActivity: const [
                    {
                      'kind': 'deposit',
                      'amount': 99999999999,
                      'status': 'completed',
                      'gateway': 'paystack',
                    },
                  ],
                ),
              ),
              scale: scale,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.drag(find.byType(ListView), const Offset(0, -500));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(
            _app(
              Scaffold(
                body: AccountPage(
                  user: const {
                    'name': 'A customer with a long legal name',
                    'username': 'customer_with_a_long_username',
                  },
                  domain: 'test',
                  hasTransactionPin: true,
                  hasAppPasscode: false,
                  onOpenPage: (_) {},
                  onSignOut: () {},
                ),
              ),
              scale: scale,
            ),
          );
          await tester.pumpAndSettle();
          await tester.drag(find.byType(ListView), const Offset(0, -800));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}

Widget _app(Widget home, {double scale = 1}) => MaterialApp(
  theme: AppTheme.light,
  home: home,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
);

class _FundingApi extends TongoPayApi {
  bool includeSecondBank = false;
  int initializations = 0;
  int verifications = 0;

  @override
  Future<Transaction> send(
    String method,
    String path, {
    String? token,
    Map<String, String>? body,
    bool bypassCache = false,
  }) async {
    expect(token, 'test-token');
    switch ('$method $path') {
      case 'GET wallet':
        return {
          'gateways': ['paystack'],
          'funding_limits': {'minimum': 10000, 'maximum': 50000000},
          'bank_transfer_available': true,
          'bank_accounts': [
            {
              'bank_name': 'Fixture Bank',
              'account_name': 'Fixture Customer',
              'account_number': '0012345678',
            },
            if (includeSecondBank) {
              'bank_name': 'Second Fixture Bank',
              'account_name': 'Fixture Customer',
              'account_number': '0098765432',
            },
          ],
          'balance': verifications == 2 ? 110870 : 12345,
        };
      case 'POST wallet/fund':
        initializations++;
        expect(body, {'amount': '1000.25', 'gateway': 'paystack'});
        return {
          'authorization_url': 'https://checkout.paystack.com/test',
          'reference': 'TNG-test-funding',
          'wallet_amount': 98525,
          'funding_fee': 1500,
          'payable_amount': 100025,
        };
      case 'POST wallet/deposits/TNG-test-funding/verify':
        verifications++;
        return verifications == 1
            ? {'status': 'pending'}
            : {'status': 'completed', 'completed': true};
    }
    throw StateError('Unexpected route $method $path');
  }
}

class _ActivityApi extends TongoPayApi {
  int cursorAttempts = 0;

  @override
  Future<Transaction> send(
    String method,
    String path, {
    String? token,
    Map<String, String>? body,
    bool bypassCache = false,
  }) async {
    final query = Uri.parse(path).queryParameters;
    switch (query['kind']) {
      case 'purchase':
        if (query['cursor'] == null) {
          return {
            'data': [
              {
                'name': 'Internet bundle',
                'amount': 9000,
                'status': 'successful',
                'created_at': '2026-10-10T10:00:00Z',
              },
            ],
            'next_cursor': 'opaque+=/',
          };
        }
        expect(query['cursor'], 'opaque+=/');
        if (++cursorAttempts == 1) throw const ApiFailure('Offline');
        return {
          'data': [
            {
              'name': 'Airtime',
              'amount': 25050,
              'status': 'successful',
              'created_at': '2026-10-09T10:00:00Z',
            },
          ],
        };
      case 'deposit':
        return {
          'data': [
            {
              'reference': 'TNG-failed',
              'amount': 100000,
              'status': 'failed',
              'gateway': 'paystack',
              'created_at': '2026-10-11T10:00:00Z',
            },
          ],
        };
      case 'adjustment':
        return {'data': []};
    }
    throw StateError('Unexpected route $method $path');
  }
}
