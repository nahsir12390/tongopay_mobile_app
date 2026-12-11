import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'app_theme.dart';
import 'auth_banner.dart';

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({
    super.key,
    required this.api,
    this.googleIdToken,
    this.googleEmail,
    this.googleName,
    this.onGoogleSignUp,
  });

  final TongoPayApi api;
  final String? googleIdToken;
  final String? googleEmail;
  final String? googleName;
  final Future<void> Function()? onGoogleSignUp;

  bool get isGoogleRegistration => googleIdToken != null;

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  static const _legal = MethodChannel('ng.tongopay/external');
  final _form = GlobalKey<FormState>();
  final _values = <String, String>{};
  bool _accepted = false;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;
  String? _registeredEmail;

  Future<void> _register() async {
    if (_busy || !_form.currentState!.validate()) return;
    if (!_accepted) {
      setState(
        () => _error =
            'Please accept the Terms and Conditions and Privacy Policy.',
      );
      return;
    }
    _form.currentState!.save();
    if (_values['password'] != _values['password_confirmation']) {
      _values.clear();
      setState(() => _error = 'The passwords do not match.');
      return;
    }
    final googleRegistration = widget.isGoogleRegistration;
    final email = googleRegistration
        ? widget.googleEmail!.toLowerCase()
        : _values['email']!.toLowerCase();
    final body = googleRegistration
        ? {
            'id_token': widget.googleIdToken!,
            'name': _values['name']!,
            'username': _values['username']!,
            'phone': _values['phone']!,
            'password': _values['password']!,
            'password_confirmation': _values['password_confirmation']!,
            'terms': '1',
          }
        : {..._values, 'email': email, 'terms': '1'};
    _values.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.send(
        'POST',
        googleRegistration ? 'google/native/register' : 'register',
        body: body,
      );
      if (!mounted) return;
      if (googleRegistration) {
        Navigator.of(context).pop(result);
      } else {
        setState(() => _registeredEmail = email);
      }
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openLegal(String page) async {
    try {
      await _legal.invokeMethod<void>('open', page);
    } on Exception {
      if (!mounted) return;
      final path = page == 'terms' ? 'terms-and-conditions' : 'privacy-policy';
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Open in your browser'),
          content: SelectableText('https://tongopay.ng/$path'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    }
  }

  Widget _field(
    String key,
    String label, {
    TextInputType keyboard = TextInputType.text,
    bool password = false,
    String? initialValue,
    bool compact = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 8 : 14),
      child: TextFormField(
        enabled: !_busy,
        initialValue: initialValue,
        keyboardType: keyboard,
        obscureText: password && !_showPassword,
        autocorrect: false,
        enableSuggestions: !password,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: label,
          isDense: compact,
          contentPadding: compact
              ? const EdgeInsets.symmetric(horizontal: 14, vertical: 12)
              : null,
        ),
        validator: (value) {
          if (value == null ||
              (password ? value.isEmpty : value.trim().isEmpty)) {
            return 'Enter your ${label.toLowerCase()}.';
          }
          return null;
        },
        onSaved: (value) => _values[key] = password ? value! : value!.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final email = _registeredEmail;
    final googleRegistration = widget.isGoogleRegistration;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: const Text('TongoPay')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AuthBanner(
                    compact: true,
                    title: email == null
                        ? googleRegistration
                              ? 'Finish creating your account'
                              : 'Create your account'
                        : 'Check your email',
                    description: email == null
                        ? googleRegistration
                              ? 'Complete your profile to use TongoPay.'
                              : 'Set up your TongoPay wallet.'
                        : 'We sent a verification link to $email.',
                  ),
                  if (googleRegistration && email == null) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Google account: ${widget.googleEmail}',
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (email != null) ...[
                    const Text(
                      'Open the link in your email, then return to TongoPay to sign in.',
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(email),
                      child: const Text('Back to sign in'),
                    ),
                  ] else
                    Card(
                      color: Colors.white,
                      elevation: 0,
                      margin: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(26),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: Form(
                          key: _form,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _field(
                                'name',
                                'Full name',
                                compact: true,
                                initialValue: googleRegistration
                                    ? widget.googleName
                                    : null,
                              ),
                              _field(
                                'username',
                                'Username',
                                compact: true,
                                initialValue: googleRegistration
                                    ? _suggestedUsername(widget.googleEmail!)
                                    : null,
                              ),
                              if (!googleRegistration)
                                _field(
                                  'email',
                                  'Email address',
                                  compact: true,
                                  keyboard: TextInputType.emailAddress,
                                ),
                              _field(
                                'phone',
                                'Phone number',
                                compact: true,
                                keyboard: TextInputType.phone,
                              ),
                              _field(
                                'password',
                                googleRegistration
                                    ? 'Create a password'
                                    : 'Password',
                                password: true,
                                compact: true,
                              ),
                              _field(
                                'password_confirmation',
                                'Confirm password',
                                password: true,
                                compact: true,
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () => setState(
                                    () => _showPassword = !_showPassword,
                                  ),
                                  child: Text(
                                    _showPassword
                                        ? 'Hide passwords'
                                        : 'Show passwords',
                                  ),
                                ),
                              ),
                              CheckboxListTile(
                                dense: true,
                                visualDensity: VisualDensity.compact,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: const Text(
                                  'I agree to the terms and acknowledge the privacy policy.',
                                  style: TextStyle(fontSize: 14, height: 1.2),
                                ),
                                value: _accepted,
                                onChanged: _busy
                                    ? null
                                    : (value) => setState(
                                        () => _accepted = value ?? false,
                                      ),
                              ),
                              Wrap(
                                children: [
                                  TextButton(
                                    onPressed: () => _openLegal('terms'),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(0, 34),
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                    ),
                                    child: const Text('Terms and Conditions'),
                                  ),
                                  TextButton(
                                    onPressed: () => _openLegal('privacy'),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(0, 34),
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                    ),
                                    child: const Text('Privacy Policy'),
                                  ),
                                ],
                              ),
                              if (_error != null)
                                Semantics(
                                  liveRegion: true,
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: Text(
                                      _error!,
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error,
                                      ),
                                    ),
                                  ),
                                ),
                              FilledButton(
                                onPressed: _busy ? null : _register,
                                child: Text(
                                  _busy
                                      ? 'Creating account…'
                                      : googleRegistration
                                      ? 'Create account with Google'
                                      : 'Create account',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (email == null &&
                      !googleRegistration &&
                      widget.onGoogleSignUp != null) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : widget.onGoogleSignUp,
                      icon: const Icon(Icons.g_mobiledata, size: 26),
                      label: const Text('Continue with Google'),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Or create an account with email',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _suggestedUsername(String email) {
    final localPart = email.split('@').first.toLowerCase();
    final cleaned = localPart.replaceAll(RegExp(r'[^a-z0-9_]'), '');
    final candidate = RegExp(r'^[a-z]').hasMatch(cleaned)
        ? cleaned
        : 'user$cleaned';
    return candidate.length >= 3
        ? candidate.substring(0, candidate.length > 30 ? 30 : candidate.length)
        : 'tongopayuser';
  }
}
