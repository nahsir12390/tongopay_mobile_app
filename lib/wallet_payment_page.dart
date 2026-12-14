import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'app_components.dart';
import 'app_theme.dart';
import 'payment_biometrics.dart';
import 'pin_keypad_field.dart';

class WalletPaymentPage extends StatefulWidget {
  const WalletPaymentPage({
    super.key,
    required this.recipient,
    required this.bundle,
    this.title = 'Pay for data',
    this.serviceLabel = 'Data bundle',
    this.customer,
    this.faceValue,
    required this.total,
    required this.owner,
    required this.submit,
  });

  final String recipient;
  final String bundle;
  final String title;
  final String serviceLabel;
  final String? customer;
  final int? faceValue;
  final int total;
  final int? owner;
  final Future<Map<String, dynamic>> Function(String pin) submit;

  @override
  State<WalletPaymentPage> createState() => _WalletPaymentPageState();
}

class _WalletPaymentPageState extends State<WalletPaymentPage> {
  final _pin = TextEditingController();
  final _form = GlobalKey<FormState>();
  late final Future<bool> _biometrics = _isEnabled();
  bool _authenticating = false;
  bool _submitting = false;
  String? _paymentError;
  String? _biometricError;

  Future<bool> _isEnabled() async {
    final owner = widget.owner;
    if (!PaymentBiometrics.supported || owner == null) return false;
    try {
      return await PaymentBiometrics.enabled(owner);
    } on Exception {
      return false;
    }
  }

  Future<void> _authorize() async {
    if (_authenticating || _submitting) return;
    setState(() {
      _authenticating = true;
      _biometricError = null;
    });
    try {
      final pin = await PaymentBiometrics.authorize(widget.owner!);
      if (mounted && pin != null && RegExp(r'^[0-9]{4}$').hasMatch(pin)) {
        await _pay(pin);
        return;
      }
    } on Exception {
      // The manual PIN remains available when biometric approval fails.
    } finally {
      if (mounted) {
        setState(() => _authenticating = false);
      }
    }
    if (mounted) {
      setState(
        () => _biometricError =
            'Biometric approval unavailable. Enter your transaction PIN.',
      );
    }
  }

  Future<void> _pay(String pin) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _paymentError = null;
    });
    _pin.clear();
    var completed = false;
    try {
      final result = await widget.submit(pin);
      completed = true;
      if (mounted) Navigator.pop(context, result);
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _paymentError = failure.message);
    } on Exception {
      if (mounted) {
        setState(
          () => _paymentError = 'Could not prepare payment on this device.',
        );
      }
    } finally {
      if (mounted && !completed) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_submitting && !_authenticating,
    child: AppScaffold(
      title: widget.title,
      body: Form(
        key: _form,
        child: ListView(
          padding: AppTheme.pagePadding,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            _paymentTotal(context),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: AppTheme.pagePadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionHeading('Purchase details'),
                    const SizedBox(height: 8),
                    SummaryLine(widget.serviceLabel, widget.bundle),
                    if (widget.customer case final String customer)
                      SummaryLine('Customer', customer),
                    if (widget.faceValue case final int value) ...[
                      SummaryLine('Service amount', formatNaira(value)),
                      if (widget.total != value)
                        SummaryLine(
                          widget.total < value ? 'Discount' : 'Service fee',
                          formatNaira((widget.total - value).abs()),
                        ),
                    ],
                    const Divider(height: 20),
                    SummaryLine('Recipient number', widget.recipient),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_submitting)
              const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionHeading('Processing transaction'),
                  LoadingSkeleton(label: 'Submitting payment'),
                ],
              )
            else ...[
              const SectionHeading('Approve payment'),
              if (_paymentError case final String error)
                MessageState(error, icon: Icons.error_outline),
              const SizedBox(height: 8),
              FutureBuilder<bool>(
                future: _biometrics,
                builder: (context, snapshot) => snapshot.data == true
                    ? OutlinedButton.icon(
                        onPressed: _authenticating ? null : _authorize,
                        icon: const Icon(Icons.fingerprint),
                        label: const Text('Pay with biometrics'),
                      )
                    : const SizedBox.shrink(),
              ),
              if (_biometricError case final String error)
                MessageState(error, icon: Icons.info_outline),
              PinKeypadField(
                enabled: !_authenticating,
                controller: _pin,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Transaction PIN',
                  counterText: '',
                ),
                validator: (value) =>
                    RegExp(r'^[0-9]{4}$').hasMatch(value ?? '')
                    ? null
                    : 'Enter your 4-digit transaction PIN.',
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _authenticating
                    ? null
                    : () {
                        if (_form.currentState!.validate()) {
                          _pay(_pin.text);
                        }
                      },
                icon: const Icon(Icons.lock_outline),
                label: Text('Pay ${formatNaira(widget.total)}'),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _paymentTotal(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: const LinearGradient(
        colors: [Color(0xFF092F38), Color(0xFF087F68)],
      ),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Total to pay',
                style: TextStyle(color: Color(0xFFD0F5E7)),
              ),
              const SizedBox(height: 6),
              Text(
                formatNaira(widget.total),
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'TongoPay wallet',
                style: TextStyle(color: Color(0xFFD0F5E7)),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        const CircleAvatar(
          radius: 23,
          backgroundColor: Color(0xFF6EE7B7),
          foregroundColor: Color(0xFF092F38),
          child: Icon(Icons.account_balance_wallet_outlined),
        ),
      ],
    ),
  );
}
