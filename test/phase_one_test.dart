import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tongopay_mobile/api.dart';
import 'package:tongopay_mobile/main.dart';
import 'package:tongopay_mobile/sign_in.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets('passcode-only device hides biometric unlock', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'device_unlock_access_token': 'test-token',
      'quick_unlock_passcode_only': 'true',
    });
    await tester.pumpWidget(MaterialApp(home: SignInScreen(api: _TestApi())));
    await tester.pumpAndSettle();
    expect(find.text('Use TongoPay passcode'), findsOneWidget);
    expect(find.text('Unlock with this device'), findsNothing);
  });

  testWidgets('remembered account uses the four-digit web passcode', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({
      'device_unlock_access_token': 'test-token',
    });
    final api = _TestApi();
    await tester.pumpWidget(MaterialApp(home: SignInScreen(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use TongoPay passcode'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('0 of 4 digits entered'), findsOneWidget);
    for (final digit in ['0', '1', '2', '3']) {
      await tester.tap(find.text(digit));
      await tester.pumpAndSettle();
    }
    expect(find.text('@test-customer'), findsOneWidget);
    expect(api.calls, [
      'GET account/app-passcode/verify',
      'POST account/app-passcode/verify',
      'GET dashboard',
    ]);
  });

  testWidgets('switch account removes the remembered mobile session', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({
      'device_unlock_access_token': 'test-token',
    });
    final api = _TestApi();
    await tester.pumpWidget(MaterialApp(home: SignInScreen(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Switch account'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to TongoPay'), findsOneWidget);
    expect(find.text('Use TongoPay passcode'), findsNothing);
    expect(api.calls.last, 'DELETE session');
    expect(
      await const FlutterSecureStorage().read(
        key: 'device_unlock_access_token',
      ),
      isNull,
    );
  });

  testWidgets('expired session falls back to full sign-in', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'device_unlock_access_token': 'test-token',
    });
    final api = _TestApi()..expired = true;
    await tester.pumpWidget(MaterialApp(home: SignInScreen(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to TongoPay'), findsOneWidget);
    expect(
      find.text('Your session has expired. Sign in again.'),
      findsOneWidget,
    );
    expect(find.text('Use TongoPay passcode'), findsNothing);
  });

  testWidgets('Native Google sign-in opens the authenticated dashboard', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(440, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final originalPlatform = GoogleSignInPlatform.instance;
    GoogleSignInPlatform.instance = _TestGoogleSignIn();
    addTearDown(() => GoogleSignInPlatform.instance = originalPlatform);
    final api = _TestApi();
    await tester.pumpWidget(MaterialApp(home: SignInScreen(api: api)));
    await tester.pumpAndSettle();
    final start = find.text('Continue with Google');
    await tester.ensureVisible(start);
    await tester.pumpAndSettle();
    await tester.tap(start);
    await tester.pumpAndSettle();

    expect(find.text('@test-customer'), findsOneWidget);
    expect(api.calls, ['POST google/native', 'GET dashboard']);
  });

  testWidgets('registration takes the customer to email verification', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(440, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _TestApi();
    await tester.pumpWidget(MaterialApp(home: SignInScreen(api: api)));
    await tester.pumpAndSettle();
    final signUp = find.text('Create an account');
    await tester.ensureVisible(signUp);
    await tester.tap(signUp);
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    const values = [
      'Test Customer',
      'test_customer',
      'test@example.test',
      '08012345678',
      'test-password',
      'test-password',
    ];
    for (var index = 0; index < values.length; index++) {
      await tester.ensureVisible(fields.at(index));
      await tester.enterText(fields.at(index), values[index]);
    }
    final consent = find.byType(Checkbox);
    await tester.ensureVisible(consent);
    await tester.pumpAndSettle();
    await tester.tap(consent);
    await tester.pump();
    final submit = find.text('Create account');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('Check your email'), findsOneWidget);
    expect(api.calls, ['POST register']);
  });

  testWidgets('sign-in loads the customer dashboard and revokes on sign-out', (
    tester,
  ) async {
    final api = _TestApi();
    await tester.pumpWidget(MaterialApp(home: SignInScreen(api: api)));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, 'test-customer');
    await tester.enterText(fields.last, 'test-password');
    final submit = find.text('Sign in with password');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('@test-customer'), findsOneWidget);
    expect(find.text('₦1,234.50'), findsOneWidget);
    expect(api.calls, ['POST login', 'GET dashboard']);

    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    final signOut = find.widgetWithText(OutlinedButton, 'Sign out');
    await tester.scrollUntilVisible(
      signOut,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(signOut);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();

    expect(find.text('Sign in to TongoPay'), findsOneWidget);
    expect(api.calls.last, 'DELETE session');
  });

  testWidgets('unauthenticated sign-in has no dashboard preview', (
    tester,
  ) async {
    await tester.pumpWidget(const TongoPayApp());
    await tester.pumpAndSettle();
    expect(find.text('Create an account'), findsOneWidget);
    final signIn = find.widgetWithText(OutlinedButton, 'Sign in');
    await tester.ensureVisible(signIn);
    await tester.pumpAndSettle();
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    expect(find.text('Sign in to TongoPay'), findsOneWidget);

    expect(find.text('Preview dashboard'), findsNothing);
  });
}

class _TestGoogleSignIn extends GoogleSignInPlatform {
  @override
  Future<void> init(InitParameters params) async {}

  @override
  bool supportsAuthenticate() => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Stream<AuthenticationEvent>? get authenticationEvents => null;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async => const AuthenticationResults(
    user: GoogleSignInUserData(
      id: 'google-account',
      email: 'test@example.test',
    ),
    authenticationTokens: AuthenticationTokenData(
      idToken: 'test-google-id-token',
    ),
  );
}

class _TestApi extends TongoPayApi {
  final calls = <String>[];
  bool expired = false;

  @override
  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    String? token,
    Map<String, String>? body,
    bool bypassCache = false,
  }) async {
    final call = '$method $path';
    calls.add(call);
    switch (call) {
      case 'POST google/native':
        expect(body?['id_token'], 'test-google-id-token');
        return {'access_token': 'test-token'};
      case 'POST register':
        expect(body?['email'], 'test@example.test');
        expect(body?['terms'], '1');
        return {'message': 'Check your email for a verification link.'};
      case 'POST login':
        expect(body?['login'], 'test-customer');
        expect(body?['password'], 'test-password');
        return {'access_token': 'test-token'};
      case 'GET account/app-passcode/verify':
        if (expired) throw const ApiFailure('Expired', status: 401);
        expect(token, 'test-token');
        return {'has_app_passcode': true};
      case 'POST account/app-passcode/verify':
        expect(token, 'test-token');
        expect(body?['passcode'], '0123');
        return {'has_app_passcode': true};
      case 'GET dashboard':
        expect(token, 'test-token');
        return {
          'user': {
            'id': 1,
            'username': 'test-customer',
            'name': 'Test Customer',
            'email': 'test@example.test',
          },
          'wallet': {'balance': 123450, 'funded': 123450, 'domain': 'test'},
          'recent_activity': [],
        };
      case 'DELETE session':
        expect(token, 'test-token');
        return {};
      default:
        throw StateError('Unexpected API call $call');
    }
  }
}
