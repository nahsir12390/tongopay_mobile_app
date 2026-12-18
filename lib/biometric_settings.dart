import 'package:local_auth/local_auth.dart';

import 'api.dart';
import 'pin_keypad_field.dart';

import 'package:material_ui/material_ui.dart';

import 'app_components.dart';
import 'app_theme.dart';
import 'device_session.dart';
import 'payment_biometrics.dart';

class BiometricSettingsScreen extends StatefulWidget {
  const BiometricSettingsScreen({
    super.key,
    required this.user,
    required this.api,
    required this.token,
    required this.rememberedSession,
    required this.hasPasscode,
  });

  final Map<String, dynamic> user;
  final TongoPayApi api;
  final String token;
  final bool rememberedSession;
  final bool hasPasscode;

  @override
  State<BiometricSettingsScreen> createState() =>
      _BiometricSettingsScreenState();
}

class _BiometricSettingsScreenState extends State<BiometricSettingsScreen> {
  bool? _passcodeOnly;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final value = await DeviceSession.passcodeOnly();
      if (mounted) setState(() => _passcodeOnly = value);
    } on Exception {
      if (mounted) setState(() => _error = 'Could not read device settings.');
    }
  }

  Future<void> _save(Future<void> Function() change, String message) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await change();
      if (mounted && message.isNotEmpty) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not update biometrics. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final owner = widget.user['id'];
    return Scaffold(
      appBar: AppBar(title: const Text('Biometrics')),
      body: ListView(
        padding: AppTheme.pagePadding,
        children: [
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.fingerprint),
              title: const Text('Use passcode only'),
              subtitle: Text(
                widget.rememberedSession && widget.hasPasscode
                    ? 'Use your four-digit TongoPay passcode to unlock this device.'
                    : 'Set a TongoPay passcode and enable quick unlock when signing in.',
              ),
              value: _passcodeOnly ?? false,
              onChanged:
                  _busy ||
                      _passcodeOnly == null ||
                      !widget.rememberedSession ||
                      !widget.hasPasscode
                  ? null
                  : (value) => _save(() async {
                      await DeviceSession.setPasscodeOnly(value);
                      if (mounted) setState(() => _passcodeOnly = value);
                    }, 'Quick unlock preference saved.'),
            ),
          ),
          if (PaymentBiometrics.supported && owner is int)
            Card(
              child: ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('Turn off biometric payments'),
                subtitle: const Text(
                  'Use your transaction PIN to approve purchases.',
                ),
                onTap: _busy
                    ? null
                    : () => _save(
                        () => PaymentBiometrics.disable(owner),
                        'Use your transaction PIN for payments.',
                      ),
              ),
            ),
          if (PaymentBiometrics.supported && owner is int)
            Card(
              child: ListTile(
                leading: const Icon(Icons.fingerprint),
                title: const Text('Enable biometric payments'),
                onTap: _busy
                    ? null
                    : () => _save(() async {
                        final pin = await PinKeypadField.showFourDigitKeypad(
                          context,
                          title: 'Enter existing transaction PIN',
                        );
                        if (!mounted || pin == null) return;
                        final result = await widget.api.send(
                          'POST',
                          'account/transaction-pin/verify',
                          token: widget.token,
                          body: {'pin': pin},
                        );
                        if (!mounted) return;
                        if (result['verified'] != true) {
                          throw const ApiFailure('PIN verification failed.');
                        }
                        final approved = await LocalAuthentication()
                            .authenticate(
                              localizedReason: 'Enable biometric payments',
                              biometricOnly: true,
                            );
                        if (!approved) {
                          throw const ApiFailure(
                            'Biometric verification was not completed.',
                          );
                        }
                        if (mounted) {
                          await PaymentBiometrics.enable(owner, pin);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Biometric payments enabled.'),
                              ),
                            );
                          }
                        }
                      }, ''),
              ),
            ),
          if (_error != null) MessageState(_error!, icon: Icons.error_outline),
        ],
      ),
    );
  }
}
