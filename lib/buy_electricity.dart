import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'app_components.dart';
import 'app_theme.dart';
import 'transaction_result_screen.dart';
import 'wallet_payment_page.dart';
import 'pending_bill_purchase.dart';

class BuyElectricityScreen extends StatefulWidget {
  const BuyElectricityScreen({
    super.key,
    required this.api,
    required this.token,
    required this.userId,
    required this.hasTransactionPin,
    required this.onPurchased,
    this.onAddMoney,
  });

  final TongoPayApi api;
  final String token;
  final int userId;
  final bool hasTransactionPin;
  final Future<void> Function() onPurchased;
  final VoidCallback? onAddMoney;

  @override
  State<BuyElectricityScreen> createState() => _BuyElectricityScreenState();
}

class _BuyElectricityScreenState extends State<BuyElectricityScreen> {
  final _form = GlobalKey<FormState>();
  final _meter = TextEditingController();
  final _amount = TextEditingController();
  List<Map<String, dynamic>> _providers = [];
  Map<String, dynamic>? _provider;
  Map<String, dynamic>? _verifiedCustomer;
  String _meterType = '1';
  String? _validationId;
  String? _purchaseReference;
  String? _error;
  String? _notice;
  final _scroll = ScrollController();
  bool _loading = true;
  bool _catalogueFailed = false;
  bool _verifying = false;
  bool _buying = false;
  bool _available = true;
  bool _purchaseAvailable = true;

  @override
  void initState() {
    super.initState();
    _restorePendingPurchase();
    _loadProviders();
  }

  Future<void> _restorePendingPurchase() async {
    try {
      final reference = await PendingBillPurchase.read(
        widget.userId,
        'electricity',
      );
      if (!mounted || reference == null) return;
      setState(() {
        _purchaseReference = reference;
        _notice = 'Checking your previous electricity payment before you start another.';
      });
      await _checkPurchaseStatus();
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _meter.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _loadProviders({bool forceRefresh = false}) async {
    if (forceRefresh &&
        (_loading || _verifying || _buying || _purchaseReference != null)) {
      return;
    }
    setState(() {
      _catalogueFailed = false;
      _notice = null;
      _clearVerification();
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.api.send(
        'GET',
        'bills/electricity/providers',
        token: widget.token,
        bypassCache: forceRefresh,
      );
      final rows = result['providers'];
      if (rows is! List) {
        throw const ApiFailure('Could not load electricity providers.');
      }
      if (!mounted) return;
      final providers = rows.whereType<Map<String, dynamic>>().toList();
      setState(() {
        _providers = providers;
        _provider = providers.isEmpty ? null : providers.first;
        _available = result['available'] == true;
        _purchaseAvailable = result['purchase_available'] == true;
        _loading = false;
        if (!_available) {
          _notice = 'Electricity payments are temporarily unavailable.';
        } else if (!_purchaseAvailable) {
          _notice = 'Meter verification is available, but bill purchases are temporarily unavailable.';
        } else if (providers.isEmpty) {
          _notice = 'No electricity providers are currently available.';
        }
      });
    } on ApiFailure catch (failure) {
      if (mounted) {
        setState(() {
          _error = failure.message;
          _catalogueFailed = true;
          _available = false;
          _purchaseAvailable = false;
          _loading = false;
        });
      }
    }
  }

  void _clearVerification() {
    _validationId = null;
    _verifiedCustomer = null;
  }

  Future<void> _verifyMeter() async {
    if (_provider == null || _verifying) return;
    final meter = _meter.text.trim();
    if (!RegExp(r'^[0-9]{6,15}$').hasMatch(meter)) {
      setState(() => _error = 'Enter a valid meter number.');
      return;
    }
    setState(() {
      _verifying = true;
      _error = null;
      _notice = null;
      _clearVerification();
    });
    try {
      final result = await widget.api.send(
        'POST',
        'electricity/validate',
        token: widget.token,
        body: {
          'provider_id': '${_provider!['id']}',
          'meter_number': meter,
          'meter_type': _meterType,
        },
      );
      if (!mounted) return;
      setState(() {
        _validationId = result['validation_id'] as String?;
        _verifiedCustomer = result;
        if (_validationId == null) {
          _error = 'The meter verification response was incomplete.';
          _clearVerification();
        } else {
          _notice = 'Meter verified. Confirm the customer details below.';
        }
      });
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  int? _faceValueKobo() {
    final raw = _amount.text.trim();
    if (!RegExp(r'^\d{3,7}(\.\d{1,2})?$').hasMatch(raw)) return null;
    final parts = raw.split('.');
    return (int.parse(parts.first) * 100) +
        int.parse((parts.length > 1 ? parts[1] : '').padRight(2, '0'));
  }

  int? get _minimumAmount => _provider?['minimum_amount'] as int?;

  int? _quotedPrice(int faceValue) {
    final bps = _provider?['customer_fee_bps'];
    if (bps is! int || bps < 0) return null;
    final fixed = _provider?['customer_fixed_fee'];
    return faceValue +
        (fixed is int ? fixed : 0) +
        ((faceValue * bps + 9999) ~/ 10000);
  }

  String _newReference() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<bool> _checkPurchaseStatus() async {
    final reference = _purchaseReference;
    if (reference == null) return false;
    final existing = await widget.api.send(
      'GET',
      'purchases/${Uri.encodeComponent(reference)}',
      token: widget.token,
    );
    if (!mounted || existing['found'] != true) {
      if (mounted) {
        setState(
          () => _notice = 'No saved payment was found yet. If you retry, TongoPay will reuse the same reference.',
        );
      }
      return false;
    }
    final status = existing['status'] as String? ?? 'pending';
    if (status != 'pending') {
      _clearVerification();
      _purchaseReference = null;
      await PendingBillPurchase.clear(widget.userId, 'electricity');
    }
    if (!mounted) return true;
    _showResult({
      ...existing,
      'reference': reference,
      'kind': 'purchase',
      'service': 'electricity',
    });
    return true;
  }

  void _showResult(Map<String, dynamic> item) {
    final owner = widget.userId;
    showTransactionResult(
      context,
      item: item,
      api: widget.api,
      token: widget.token,
      refresh: widget.onPurchased,
      freshForm: widget,
      onResolved: () => PendingBillPurchase.clear(owner, 'electricity'),
    );
  }

  Future<void> _purchase() async {
    if (_buying) return;
    if (!widget.hasTransactionPin) {
      setState(
        () => _error = 'Set a transaction PIN in My account before purchasing.',
      );
      return;
    }
    if (!_purchaseAvailable) {
      setState(
        () => _error = 'Electricity purchases are temporarily unavailable.',
      );
      return;
    }
    if (_validationId == null || !_form.currentState!.validate()) return;
    final faceValue = _faceValueKobo();
    if (faceValue == null) return;
    setState(() => _buying = true);
    Map<String, dynamic> quote;
    try {
      quote = await widget.api.send(
        'POST',
        'electricity/quote',
        token: widget.token,
        body: {'face_value': '$faceValue', 'validation_id': _validationId!},
      );
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
      return;
    } finally {
      if (mounted) setState(() => _buying = false);
    }
    if (!mounted) return;
    final quoted = quote['total'];
    final quoteReference = quote['quote_reference'];
    if (quoted is! int || quoteReference is! String) {
      setState(() => _error = 'The electricity quote is unavailable.');
      return;
    }

    final customer = _verifiedCustomer!;
    final paymentPin = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => WalletPaymentPage(
          title: 'Pay for electricity',
          serviceLabel: 'Electricity provider',
          bundle: customer['provider']?.toString() ?? 'Electricity',
          customer: customer['customer_name']?.toString(),
          recipient: customer['meter_number']?.toString() ?? _meter.text.trim(),
          faceValue: faceValue,
          total: quoted,
          owner: widget.userId,
        ),
      ),
    );
    if (paymentPin == null || !mounted || _buying) return;

    final retrying = _purchaseReference != null;

    setState(() {
      _buying = true;
      _error = null;
      _notice = null;
    });
    try {
      if (retrying) {
        await _checkPurchaseStatus();
        return;
      }
      _purchaseReference ??= _newReference();
      await PendingBillPurchase.save(
        widget.userId,
        'electricity',
        _purchaseReference!,
      );
      final result = await widget.api.send(
        'POST',
        'purchases/electricity',
        token: widget.token,
        body: {
          'reference': _purchaseReference!,
          'validation_id': _validationId!,
          'amount': _amount.text.trim(),
          'quoted_price': '$quoted',
          'quote_reference': quoteReference,
          'pin': paymentPin,
        },
      );
      if (!mounted) return;
      final resultItem = <String, dynamic>{
        'reference': _purchaseReference,
        ...result,
        'kind': 'purchase',
        'service': 'electricity',
      };
      final status = result['status'] as String? ?? 'pending';
      if (status != 'pending') {
        _clearVerification();
        _purchaseReference = null;
        await PendingBillPurchase.clear(widget.userId, 'electricity');
      } else {
        _clearVerification();
      }
      if (!mounted) return;
      _showResult(resultItem);
    } on ApiFailure catch (failure) {
      if (mounted && failure.status == null && _purchaseReference != null) {
        _showResult({
          'kind': 'purchase',
          'service': 'electricity',
          'reference': _purchaseReference,
          'status': 'pending',
        });
        return;
      }
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: 'Electricity',
    body: _loading
        ? const Padding(
            padding: AppTheme.pagePadding,
            child: LoadingSkeleton(label: 'Loading electricity companies'),
          )
        : RefreshIndicator(
            onRefresh: () => _loadProviders(forceRefresh: true),
            child: ListView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: AppTheme.pagePadding,
              children: [
                if (!widget.hasTransactionPin)
                  const _ElectricityMessage(
                    'Set a transaction PIN in My account before purchasing.',
                    warning: true,
                  ),
                if (_error != null) _ElectricityMessage(_error!, warning: true),
                if (_error?.toLowerCase().contains(
                          'insufficient wallet balance',
                        ) ==
                        true &&
                    widget.onAddMoney != null)
                  OutlinedButton.icon(
                    onPressed: widget.onAddMoney,
                    icon: const Icon(Icons.add),
                    label: const Text('Add money'),
                  ),
                if (_notice != null)
                  _ElectricityMessage(
                    _notice!,
                    warning: !_available || !_purchaseAvailable,
                  ),
                if ((_catalogueFailed ||
                        !_available ||
                        !_purchaseAvailable ||
                        _providers.isEmpty) &&
                    _purchaseReference == null)
                  OutlinedButton.icon(
                    onPressed: _verifying || _buying
                        ? null
                        : () => _loadProviders(forceRefresh: true),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Refresh availability'),
                  ),
                if (_purchaseReference != null)
                  OutlinedButton.icon(
                    onPressed: _buying
                        ? null
                        : () async {
                            setState(() {
                              _buying = true;
                              _error = null;
                            });
                            try {
                              await _checkPurchaseStatus();
                            } on ApiFailure catch (failure) {
                              if (mounted) {
                                setState(() => _error = failure.message);
                              }
                            } finally {
                              if (mounted) setState(() => _buying = false);
                            }
                          },
                    icon: _buying
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    label: Text(
                      _buying ? 'Checking payment...' : 'Check payment status',
                    ),
                  ),
                _section('Meter details', Icons.bolt_outlined, [
                  DropdownButtonFormField<Map<String, dynamic>>(
                    isExpanded: true,
                    initialValue: _provider,
                    decoration: const InputDecoration(
                      labelText: 'Electricity provider',
                    ),
                    items: [
                      for (final provider in _providers)
                        DropdownMenuItem(
                          value: provider,
                          child: Text(
                            provider['name'] as String? ?? 'Provider',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _verifying || _buying || !_available
                        ? null
                        : (value) => setState(() {
                            _provider = value;
                            _clearVerification();
                            _notice = null;
                          }),
                  ),
                  const SizedBox(height: 14),
                  if (_minimumAmount case final int minimum) ...[
                    Text(
                      'Minimum payment: ${formatNaira(minimum)}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: _meter,
                    enabled: !_verifying && !_buying,
                    keyboardType: TextInputType.number,
                    maxLength: 15,
                    decoration: const InputDecoration(
                      labelText: 'Meter number',
                      prefixIcon: Icon(Icons.numbers),
                    ),
                    onChanged: (_) => setState(() {
                      _clearVerification();
                      _notice = null;
                    }),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: _meterType,
                    decoration: const InputDecoration(labelText: 'Meter type'),
                    items: const [
                      DropdownMenuItem(value: '1', child: Text('Prepaid')),
                      DropdownMenuItem(value: '2', child: Text('Postpaid')),
                    ],
                    onChanged: _verifying || _buying
                        ? null
                        : (value) => setState(() {
                            _meterType = value ?? '1';
                            _clearVerification();
                            _notice = null;
                          }),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed:
                        _verifying ||
                            _buying ||
                            !_available ||
                            _provider == null
                        ? null
                        : _verifyMeter,
                    icon: _verifying
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.verified_user_outlined),
                    label: Text(
                      _verifying ? 'Verifying meter...' : 'Verify meter',
                    ),
                  ),
                ]),
                if (_verifiedCustomer != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: const Color(0xFFE8F7F0),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Verified customer',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _verifiedCustomer!['customer_name'] as String? ??
                                '',
                          ),
                          if ((_verifiedCustomer!['address'] as String? ?? '')
                              .isNotEmpty)
                            Text(_verifiedCustomer!['address'] as String),
                          const Text('Verification expires after 10 minutes.'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Form(
                    key: _form,
                    child: _section(
                      'Payment details',
                      Icons.account_balance_wallet_outlined,
                      [
                        TextFormField(
                          controller: _amount,
                          enabled: !_buying,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Amount (₦)',
                            helperText: _minimumAmount == null
                                ? null
                                : 'Minimum: ${formatNaira(_minimumAmount!)}',
                          ),
                          validator: (value) {
                            final amount = _faceValueKobo();
                            final minimum = _minimumAmount ?? 10000;
                            if (amount != null &&
                                amount >= minimum &&
                                amount <= 500000000) {
                              return null;
                            }
                            return 'Enter an amount between ${formatNaira(minimum)} and ${formatNaira(500000000)}.';
                          },
                        ),
                        if (_faceValueKobo() != null &&
                            _quotedPrice(_faceValueKobo()!) != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'Total charge: ${formatNaira(_quotedPrice(_faceValueKobo()!)!)}',
                            ),
                          ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed:
                              _buying ||
                                  !widget.hasTransactionPin ||
                                  !_purchaseAvailable
                              ? null
                              : _purchase,
                          icon: _buying
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.lock_outline),
                          label: Text(
                            _buying ? 'Processing...' : 'Review payment',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
  );
  Widget _section(String title, IconData icon, List<Widget> fields) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: AppTheme.pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: tongoGreen),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...fields,
        ],
      ),
    ),
  );
}

class _ElectricityMessage extends StatelessWidget {
  const _ElectricityMessage(this.message, {required this.warning});
  final String message;
  final bool warning;

  @override
  Widget build(BuildContext context) => MessageState(
    message,
    icon: warning ? Icons.error_outline : Icons.info_outline,
  );
}
