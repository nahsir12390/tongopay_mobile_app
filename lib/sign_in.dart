import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'app_theme.dart';
import 'device_session.dart';
import 'home.dart';
import 'pin_keypad_field.dart';
import 'sign_up.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, this.api, this.openRegistration = false});

  final TongoPayApi? api;
  final bool openRegistration;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  static const _googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '1015023332615-ogbsd0tkj5qojnq70pfil1kjq3od9r0n.apps.googleusercontent.com',
  );
  bool _showPassword = false;
  bool _busy = false;
  bool _deviceUnlockEnabled = false;
  bool _hasSavedSession = false;
  bool _loadingSignIn = true;
  bool _passcodeOnly = false;
  bool _hasAppPasscode = false;
  bool _showCredentials = false;
  String? _error;
  String? _unlockError;
  Future<void>? _googleInitialization;
  final _login = TextEditingController();
  final _password = TextEditingController();
  late final _api = widget.api ?? TongoPayApi();

  @override
  void initState() {
    super.initState();
    _loadSignInOptions();
    if (widget.openRegistration) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openSignUp();
      });
    }
  }

  Future<void> _loadSignInOptions() async {
    try {
      await _restoreDeviceSession();
    } finally {
      if (mounted) setState(() => _loadingSignIn = false);
    }
  }

  Future<void> _restoreDeviceSession({bool authenticate = false}) async {
    if (_busy) return;
    String? token;
    try {
      token = await DeviceSession.read();
    } catch (_) {
      if (mounted && _hasSavedSession) {
        setState(
          () => _unlockError =
              'Could not read your saved session. Sign in with your password.',
        );
      }
      return;
    }
    if (!mounted || token == null || token.isEmpty) return;
    if (!authenticate) {
      bool passcodeOnly;
      try {
        passcodeOnly = await DeviceSession.passcodeOnly();
      } on Exception {
        passcodeOnly = true;
      }
      if (!mounted || _busy) return;
      bool hasPasscode = false;
      try {
        final result = await _api
            .send('GET', 'account/app-passcode/verify', token: token)
            .timeout(const Duration(seconds: 5), onTimeout: () => {});
        hasPasscode = result['has_app_passcode'] == true;
      } on ApiFailure catch (failure) {
        if (failure.status == 401) {
          await _forgetExpiredSession(token);
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _passcodeOnly = passcodeOnly;
        _deviceUnlockEnabled = true;
        _hasSavedSession = true;
        _hasAppPasscode = hasPasscode;
        if (passcodeOnly && !hasPasscode) _showCredentials = true;
      });
      return;
    }
    setState(() {
      _deviceUnlockEnabled = true;
      _hasSavedSession = true;
      _busy = true;
      _error = null;
      _unlockError = null;
    });
    try {
      final authenticated = await DeviceSession.authenticate();
      if (!mounted) return;
      if (authenticated) {
        await _api.send('GET', 'account/app-passcode/verify', token: token);
        if (!mounted) return;
        await _openAccount({'access_token': token}, fromDeviceUnlock: true);
      } else {
        setState(() {
          _busy = false;
          _unlockError = 'Device unlock did not complete. Check that Android has a screen-lock PIN or fingerprint set, then try again.';
        });
      }
    } on ApiFailure catch (failure) {
      if (failure.status == 401) await _forgetExpiredSession(token);
      if (mounted) {
        setState(() {
          _busy = false;
          _unlockError = failure.message;
        });
      }
    } on PlatformException {
      if (mounted) {
        setState(() {
          _busy = false;
          _unlockError = 'Device unlock is unavailable. Check your Android screen-lock settings or sign in with your password.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _unlockError = 'Could not open device unlock. Try again or sign in with your password.';
        });
      }
    }
  }

  Future<void> _useAppPasscode() async {
    if (_busy) return;
    final passcode = await PinKeypadField.showFourDigitKeypad(
      context,
      title: 'Use TongoPay passcode',
    );
    if (passcode == null || !mounted || _busy) return;
    setState(() {
      _busy = true;
      _unlockError = null;
    });
    String? token;
    try {
      token = await DeviceSession.read();
      if (token == null || token.isEmpty) {
        throw const ApiFailure(
          'Sign in with your password to restore quick access.',
        );
      }
      await _api.send(
        'POST',
        'account/app-passcode/verify',
        token: token,
        body: {'passcode': passcode},
      );
      if (mounted) {
        await _openAccount({'access_token': token}, fromDeviceUnlock: true);
      }
    } on ApiFailure catch (failure) {
      if (failure.status == 401 && token != null) {
        await _forgetExpiredSession(token);
      } else if (mounted) {
        setState(() => _unlockError = failure.message);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _unlockError =
              'Quick access is unavailable. Sign in with your password.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgetExpiredSession(String token) async {
    try {
      if (await DeviceSession.read() != token) return;
      await DeviceSession.clear();
    } on Exception {
      // The server has already rejected the token.
    }
    if (mounted) {
      setState(() {
        _hasSavedSession = false;
        _hasAppPasscode = false;
        _error = 'Your session has expired. Sign in again.';
      });
    }
  }

  Future<void> _switchAccount() async {
    setState(() => _busy = true);
    try {
      final token = await DeviceSession.read();
      await DeviceSession.clear();
      if (token != null) await _api.send('DELETE', 'session', token: token);
    } on Exception {
      // A network error must not prevent switching after local removal.
    } finally {
      if (mounted) {
        _login.clear();
        _password.clear();
        setState(() {
          _hasSavedSession = false;
          _hasAppPasscode = false;
          _deviceUnlockEnabled = false;
          _showCredentials = true;
          _unlockError = null;
          _error = null;
          _busy = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _login.dispose();
    _password.dispose();
    _api.close();
    super.dispose();
  }

  Future<void> _googleSignIn() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_googleServerClientId.isEmpty) {
        throw const ApiFailure('Google sign-in is not configured in this app.');
      }
      _googleInitialization ??= GoogleSignIn.instance.initialize(
        serverClientId: _googleServerClientId,
      );
      await _googleInitialization;
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const ApiFailure('Google did not return a verified sign-in.');
      }
      final session = await _api.send(
        'POST',
        'google/native',
        body: {'id_token': idToken},
      );
      if (session['status'] == 'registration_required') {
        if (!mounted) return;
        final registration = await Navigator.of(context)
            .push<Map<String, dynamic>>(
              MaterialPageRoute(
                builder: (_) => SignUpScreen(
                  api: _api,
                  googleIdToken: idToken,
                  googleEmail: session['email'] as String? ?? account.email,
                  googleName: session['name'] as String? ?? account.displayName,
                ),
              ),
            );
        if (registration != null) await _openAccount(registration);
        return;
      }
      await _openAccount(session);
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Google sign-in could not finish. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn() async {
    if (_busy) return;
    final login = _login.text.trim();
    final password = _password.text;
    if (login.isEmpty || password.isEmpty) {
      setState(() => _error = 'Enter your email or username and password.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final session = await _api.send(
        'POST',
        'login',
        body: {'login': login, 'password': password},
      );
      await _openAccount(session);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      final invalidCredentials = failure.message.toLowerCase().contains(
        'do not match our records',
      );
      setState(() {
        _busy = false;
        if (invalidCredentials) _showPassword = false;
        _error = invalidCredentials
            ? 'Check your email or username and password, then try again.'
            : failure.message;
      });
    }
  }

  Future<void> _openAccount(
    Map<String, dynamic> session, {
    bool fromDeviceUnlock = false,
  }) async {
    final token = session['access_token'];
    if (token is! String || token.isEmpty) {
      throw const ApiFailure('TongoPay did not return a session.');
    }
    if (!fromDeviceUnlock) {
      try {
        if (_deviceUnlockEnabled) {
          await DeviceSession.save(token);
        } else {
          await DeviceSession.clear();
        }
      } catch (_) {
        // A secure-storage issue must not prevent an otherwise valid sign-in.
      }
    }
    if (!mounted) return;
    _password.clear();
    setState(() {
      _busy = false;
    });
    final exit = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => CustomerHome(
          api: _api,
          token: token,
          protectWithDeviceAuth: _deviceUnlockEnabled || fromDeviceUnlock,
        ),
      ),
    );
    if (exit == 'lock') {
      await _restoreDeviceSession();
      return;
    }
    if (exit != 'sign-out') return;
    if (mounted) setState(() => _hasSavedSession = false);
    try {
      await _api.send('DELETE', 'session', token: token);
    } on ApiFailure {
      // The app discards its in-memory token when the dashboard closes.
    }
    try {
      await DeviceSession.clear();
    } catch (_) {
      // The server session has already been revoked where possible.
    }
  }

  Future<void> _openSignUp() async {
    FocusScope.of(context).unfocus();
    final email = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => SignUpScreen(
          api: _api,
          onGoogleSignUp: () async {
            Navigator.of(context).pop();
            await _googleSignIn();
          },
        ),
      ),
    );
    if (!mounted || email == null) return;
    _login.text = email;
    _password.clear();
    setState(() => _error = null);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Verify your email, then sign in.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingSignIn) {
      return const Scaffold(
        backgroundColor: AppTheme.background,
        body: Center(
          child: CircularProgressIndicator(
            semanticsLabel: 'Loading sign-in options',
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(
                    child: Image(
                      image: ResizeImage(
                        AssetImage('assets/tongopay-mark.png'),
                        width: 420,
                      ),
                      width: 118,
                      height: 84,
                      semanticLabel: 'TongoPay',
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    _hasSavedSession ? 'Welcome back' : 'Sign in to TongoPay',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: tongoInk,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _hasSavedSession
                        ? 'Unlock your TongoPay account to continue.'
                        : 'Enter your account details to continue.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFF48665E)),
                  ),
                  const SizedBox(height: 24),
                  if (_hasSavedSession) ...[
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!_passcodeOnly) ...[
                              FilledButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _restoreDeviceSession(
                                        authenticate: true,
                                      ),
                                icon: const Icon(Icons.fingerprint),
                                label: const Text('Unlock with this device'),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 54),
                                ),
                              ),
                              if (_hasAppPasscode) const SizedBox(height: 10),
                            ],
                            if (_hasAppPasscode)
                              OutlinedButton.icon(
                                onPressed: _busy ? null : _useAppPasscode,
                                icon: const Icon(Icons.dialpad),
                                label: const Text('Use TongoPay passcode'),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 52),
                                ),
                              ),
                            const SizedBox(height: 6),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => setState(
                                      () =>
                                          _showCredentials = !_showCredentials,
                                    ),
                              child: Text(
                                _showCredentials
                                    ? 'Hide password sign-in'
                                    : 'Use password instead',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_unlockError != null) ...[
                      const SizedBox(height: 8),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _unlockError!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                  ],
                  if (!_hasSavedSession || _showCredentials) ...[
                    Card(
                      margin: EdgeInsets.zero,
                      elevation: 0,
                      color: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(26),
                        side: const BorderSide(color: Color(0xFFDDE9E3)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_hasSavedSession) ...[
                              Text(
                                'Use your password',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 16),
                            ],
                            const _FieldLabel('Email or username'),
                            TextField(
                              controller: _login,
                              enabled: !_busy,
                              decoration: _emailDecoration,
                              textInputAction: TextInputAction.next,
                              autocorrect: false,
                            ),
                            const SizedBox(height: 16),
                            const _FieldLabel('Password'),
                            TextField(
                              controller: _password,
                              enabled: !_busy,
                              onSubmitted: (_) => _signIn(),
                              obscureText: !_showPassword,
                              enableSuggestions: false,
                              autocorrect: false,
                              decoration:
                                  const InputDecoration(
                                    hintText: 'Enter your password',
                                    prefixIcon: Icon(
                                      Icons.lock_outline,
                                      size: 20,
                                    ),
                                  ).copyWith(
                                    suffixIcon: IconButton(
                                      tooltip: _showPassword
                                          ? 'Hide password'
                                          : 'Show password',
                                      icon: Icon(
                                        _showPassword
                                            ? Icons.visibility_off_outlined
                                            : Icons.visibility_outlined,
                                        size: 21,
                                      ),
                                      onPressed: () => setState(
                                        () => _showPassword = !_showPassword,
                                      ),
                                    ),
                                  ),
                            ),
                            const SizedBox(height: 6),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: _deviceUnlockEnabled,
                              onChanged: _busy
                                  ? null
                                  : (enabled) => setState(() {
                                      _deviceUnlockEnabled = enabled ?? false;
                                    }),
                              title: const Text(
                                'Enable quick unlock on this device',
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  _error!,
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            FilledButton(
                              onPressed: _busy ? null : _signIn,
                              style: FilledButton.styleFrom(
                                disabledBackgroundColor: const Color(
                                  0xFFDCEBE3,
                                ),
                                disabledForegroundColor: const Color(
                                  0xFF47645A,
                                ),
                                minimumSize: const Size(0, 50),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(15),
                                ),
                              ),
                              child: Text(
                                _busy ? 'Signing in…' : 'Sign in with password',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _googleSignIn,
                      icon: const Text(
                        'G',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 19,
                        ),
                      ),
                      label: const Text('Continue with Google'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        backgroundColor: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: _busy ? null : _openSignUp,
                      child: const Text('Create an account'),
                    ),
                  ],
                  if (_hasSavedSession)
                    TextButton.icon(
                      onPressed: _busy ? null : _switchAccount,
                      icon: const Icon(Icons.swap_horiz),
                      label: const Text('Switch account'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _emailDecoration = InputDecoration(
    hintText: 'Enter your email or username',
    prefixIcon: Icon(Icons.person_outline, size: 20),
  );
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Text(
        text,
        style: const TextStyle(
          color: tongoInk,
          fontWeight: FontWeight.w700,
          fontSize: 14,
        ),
      ),
    );
  }
}
