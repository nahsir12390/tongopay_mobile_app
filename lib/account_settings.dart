import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'payment_biometrics.dart';
import 'app_components.dart';
import 'app_theme.dart';
import 'pin_keypad_field.dart';

class AccountSettingsScreen extends StatefulWidget {
  const AccountSettingsScreen({
    super.key,
    required this.api,
    required this.token,
    required this.page,
    required this.user,
    required this.onSaved,
  });

  final TongoPayApi api;
  final String token;
  final String page;
  final Map<String, dynamic> user;
  final Future<void> Function() onSaved;

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.user['name'] as String? ?? '',
  );
  late final _username = TextEditingController(
    text: widget.user['username'] as String? ?? '',
  );
  late final _phone = TextEditingController(
    text: widget.user['phone'] as String? ?? '',
  );
  final _pin = TextEditingController();
  final _confirmation = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _showSecrets = false;
  bool _enableBiometrics = false;

  bool get _profile => widget.page == 'profile';
  bool get _transactionPin => widget.page == 'transaction-pin';
  String get _title => switch (widget.page) {
    'profile' => 'Manage profile',
    'transaction-pin' => 'Transaction PIN',
    _ => 'Quick-access passcode',
  };

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _phone.dispose();
    _pin.dispose();
    _confirmation.dispose();
    _password.dispose();
    super.dispose();
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'This field is required.' : null;

  String? _pinValidator(String? value) =>
      RegExp(r'^\d{4}$').hasMatch(value ?? '') ? null : 'Enter a 4-digit PIN.';

  String? _confirmationValidator(String? value) =>
      value == _pin.text ? null : 'The PINs do not match.';

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      late final String method;
      late final String path;
      late final Map<String, String> body;
      if (_profile) {
        method = 'PATCH';
        path = 'account/profile';
        body = {
          'name': _name.text.trim(),
          'username': _username.text.trim(),
          'phone': _phone.text.trim(),
          'current_password': _password.text,
        };
      } else if (_transactionPin) {
        method = 'POST';
        path = 'account/transaction-pin';
        body = {
          'pin': _pin.text,
          'pin_confirmation': _confirmation.text,
          'current_password': _password.text,
        };
      } else {
        method = 'POST';
        path = 'account/app-passcode';
        body = {
          'pin': _pin.text,
          'pin_confirmation': _confirmation.text,
          'current_password': _password.text,
        };
      }
      await widget.api.send(method, path, token: widget.token, body: body);
      var savedMessage = 'Changes saved';
      final owner = widget.user['id'];
      if (_transactionPin && PaymentBiometrics.supported && owner is int) {
        try {
          await PaymentBiometrics.disable(owner);
          if (_enableBiometrics) {
            await PaymentBiometrics.enable(owner, _pin.text);
          }
        } on Exception {
          savedMessage =
              'PIN saved. Biometric payment setup could not be updated.';
        }
      }
      await widget.onSaved();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(savedMessage)));
        Navigator.of(context).pop();
      }
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: _title,
    body: Form(
      key: _form,
      child: ListView(
        padding: AppTheme.pagePadding,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          if (_profile)
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: AppTheme.tint,
                foregroundColor: tongoGreen,
                child: Icon(Icons.badge_outlined),
              ),
              title: Text('Personal information'),
            )
          else
            Text(
              _profile
                  ? 'Update the details used on your TongoPay account.'
                  : _transactionPin
                  ? 'Enter your TongoPay account password to set or reset your transaction PIN.'
                  : 'Enter your TongoPay account password to set or reset your web quick-access passcode.',
            ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            MessageState(_error!, icon: Icons.error_outline),
          ],
          const SizedBox(height: 16),
          if (_profile) ...[
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: AppTheme.pagePadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _name,
                      enabled: !_busy,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Full name',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: _required,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _username,
                      enabled: !_busy,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Username',
                        prefixIcon: Icon(Icons.alternate_email),
                      ),
                      validator: (value) =>
                          RegExp(r'^[a-zA-Z][a-zA-Z0-9_]{2,29}$')
                              .hasMatch(value ?? '')
                          ? null
                          : 'Use 3–30 letters, numbers or underscores; start with a letter.',
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _phone,
                      enabled: !_busy,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Phone number',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                      validator: (value) =>
                          value == null ||
                              value.isEmpty ||
                              RegExp(r'^0[789][01][0-9]{8}$').hasMatch(value)
                          ? null
                          : 'Enter a valid Nigerian phone number.',
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: widget.user['email'] as String? ?? '',
                      readOnly: true,
                      maxLines: null,
                      decoration: const InputDecoration(
                        labelText: 'Email address',
                        prefixIcon: Icon(Icons.mail_outline),
                        helperText:
                            'Contact support to change your verified email.',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const SectionHeading('Confirm changes'),
            const SizedBox(height: 8),
            _passwordField('Current password'),
          ] else ...[
            _passwordField('Account password'),
            const SizedBox(height: 12),
            PinKeypadField(
              controller: _pin,
              enabled: !_busy,
              obscureText: !_showSecrets,
              decoration: InputDecoration(
                labelText: _transactionPin
                    ? 'New transaction PIN'
                    : 'New passcode',
                counterText: '',
              ),
              validator: _pinValidator,
            ),
            const SizedBox(height: 12),
            PinKeypadField(
              controller: _confirmation,
              enabled: !_busy,
              obscureText: !_showSecrets,
              decoration: InputDecoration(
                labelText: _transactionPin ? 'Confirm PIN' : 'Confirm passcode',
                counterText: '',
              ),
              validator: _confirmationValidator,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() => _showSecrets = !_showSecrets),
                child: Text(_showSecrets ? 'Hide PINs' : 'Show PINs'),
              ),
            ),
          ],
          if (_transactionPin &&
              PaymentBiometrics.supported &&
              widget.user['id'] is int)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _enableBiometrics,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _enableBiometrics = value),
              title: const Text('Enable biometric payments'),
              subtitle: const Text(
                'Use biometrics on this device after saving your new PIN.',
              ),
            ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : _save,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check),
            label: Text(_busy ? 'Saving...' : 'Save changes'),
          ),
        ],
      ),
    ),
  );

  Widget _passwordField(String label) => TextFormField(
    controller: _password,
    enabled: !_busy,
    obscureText: !_showSecrets,
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: const Icon(Icons.lock_outline),
      suffixIcon: _profile
          ? IconButton(
              tooltip: _showSecrets ? 'Hide password' : 'Show password',
              onPressed: _busy
                  ? null
                  : () => setState(() => _showSecrets = !_showSecrets),
              icon: Icon(
                _showSecrets
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            )
          : null,
    ),
    validator: _required,
  );
}
