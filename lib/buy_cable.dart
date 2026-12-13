import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'app_components.dart';
import 'app_theme.dart';
import 'transaction_result_screen.dart';
import 'wallet_payment_page.dart';
import 'pending_bill_purchase.dart';

class BuyCableScreen extends StatefulWidget {
  const BuyCableScreen({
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
  State<BuyCableScreen> createState() => _BuyCableScreenState();
}

class _BuyCableScreenState extends State<BuyCableScreen> {
  final _smartcard = TextEditingController();
  List<Map<String, dynamic>> _providers = [];
  Map<String, dynamic>? _provider;
  List<Map<String, dynamic>> _plans = [];
  Map<String, dynamic>? _plan;
  Map<String, dynamic>? _verifiedCustomer;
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
    _loadCatalog();
  }

  Future<void> _restorePendingPurchase() async {
    try {
      final reference = await PendingBillPurchase.read(widget.userId, 'cable');
      if (!mounted || reference == null) return;
      setState(() {
        _purchaseReference = reference;
        _notice =
            'Checking your previous Cable TV payment before you start another.';
      });
      await _checkPurchaseStatus();
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _smartcard.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog({bool forceRefresh = false}) async {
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
        'bills/cable/catalog',
        token: widget.token,
        bypassCache: forceRefresh,
      );
      final rows = result['providers'];
      if (rows is! List) {
        throw const ApiFailure('Could not load Cable TV providers.');
      }
      if (!mounted) return;
      final providers = rows.whereType<Map<String, dynamic>>().toList();
      final first = providers.isEmpty ? null : providers.first;
      final firstPlans =
          (first?['plans'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .toList() ??
          [];
      setState(() {
        _providers = providers;
        _provider = first;
        _plans = firstPlans;
        _plan = firstPlans.isEmpty ? null : firstPlans.first;
        _available = result['available'] == true;
        _purchaseAvailable = result['purchase_available'] == true;
        _loading = false;
        _notice = null;
        if (!_available) {
          _notice = 'Cable TV payments are temporarily unavailable.';
        } else if (providers.isEmpty) {
          _notice = 'No Cable TV packages are available right now.';
        } else if (!_purchaseAvailable) {
          _notice = 'Smartcard verification is available, but payments are temporarily unavailable.';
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

  Future<void> _verifySmartcard() async {
    if (_provider == null || _verifying) return;
    final smartcard = _smartcard.text.trim();
    if (!RegExp(r'^[0-9]{6,15}$').hasMatch(smartcard)) {
      setState(() => _error = 'Enter a valid smartcard number.');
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
        'cable/validate',
        token: widget.token,
        body: {
          'provider_id': '${_provider!['id']}',
          'smartcard_number': smartcard,
        },
      );
      if (!mounted) return;
      setState(() {
        _validationId = result['validation_id'] as String?;
        _verifiedCustomer = result;
        if (_validationId == null) {
          _clearVerification();
          _error = 'The smartcard verification response was incomplete.';
        } else {
          _notice = 'Smartcard verified. Confirm the subscriber details below.';
        }
      });
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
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
      await PendingBillPurchase.clear(widget.userId, 'cable');
    }
    if (!mounted) return true;
    _showResult({
      ...existing,
      'reference': reference,
      'kind': 'purchase',
      'service': 'cable',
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
      onResolved: () => PendingBillPurchase.clear(owner, 'cable'),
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
      setState(() => _error = 'Cable TV payments are temporarily unavailable.');
      return;
    }
    if (_validationId == null || _plan == null) return;
    final price = _plan!['price'];
    if (price is! int || price < 1) {
      setState(
        () =>
            _error = 'This package price is unavailable. Reload and try again.',
      );
      return;
    }
    final customer = _verifiedCustomer!;
    final paymentPin = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => WalletPaymentPage(
          title: 'Pay for cable TV',
          serviceLabel: 'Package',
          bundle: '${customer['provider']} ? ${_plan!['name']}',
          customer: customer['customer_name']?.toString(),
          recipient:
              customer['smartcard_number']?.toString() ??
              _smartcard.text.trim(),
          total: price,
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
        'cable',
        _purchaseReference!,
      );
      final result = await widget.api.send(
        'POST',
        'purchases/cable',
        token: widget.token,
        body: {
          'reference': _purchaseReference!,
          'validation_id': _validationId!,
          'plan_id': '${_plan!['id']}',
          'quoted_price': '$price',
          'pin': paymentPin,
        },
      );
      if (!mounted) return;
      final resultItem = <String, dynamic>{
        'reference': _purchaseReference,
        ...result,
        'kind': 'purchase',
        'service': 'cable',
      };
      final status = result['status'] as String? ?? 'pending';
      _clearVerification();
      if (status != 'pending') {
        _purchaseReference = null;
        await PendingBillPurchase.clear(widget.userId, 'cable');
      }
      if (!mounted) return;
      _showResult(resultItem);
    } on ApiFailure catch (failure) {
      if (mounted && failure.status == null && _purchaseReference != null) {
        _showResult({
          'kind': 'purchase',
          'service': 'cable',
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
    title: 'Cable TV',
    body: _loading
        ? const Padding(
            padding: AppTheme.pagePadding,
            child: LoadingSkeleton(label: 'Loading Cable TV packages'),
          )
        : RefreshIndicator(
            onRefresh: () => _loadCatalog(forceRefresh: true),
            child: ListView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: AppTheme.pagePadding,
              children: [
                if (!widget.hasTransactionPin)
                  const _CableMessage(
                    'Set a transaction PIN in My account before purchasing.',
                    warning: true,
                  ),
                if (_error != null) _CableMessage(_error!, warning: true),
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
                  _CableMessage(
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
                        : () => _loadCatalog(forceRefresh: true),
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
                DropdownButtonFormField<Map<String, dynamic>>(
                  initialValue: _provider,
                  decoration: const InputDecoration(labelText: 'TV provider'),
                  items: [
                    for (final provider in _providers)
                      DropdownMenuItem(
                        value: provider,
                        child: Text(provider['name'] as String? ?? 'Provider'),
                      ),
                  ],
                  onChanged: _verifying || _buying || !_available
                      ? null
                      : (value) => setState(() {
                          _provider = value;
                          _plans =
                              (value?['plans'] as List?)
                                  ?.whereType<Map<String, dynamic>>()
                                  .toList() ??
                              [];
                          _plan = _plans.isEmpty ? null : _plans.first;
                          _clearVerification();
                          _notice = null;
                        }),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _smartcard,
                  enabled: !_verifying && !_buying,
                  keyboardType: TextInputType.number,
                  maxLength: 15,
                  decoration: const InputDecoration(
                    labelText: 'Smartcard number',
                  ),
                  onChanged: (_) => setState(() {
                    _clearVerification();
                    _notice = null;
                  }),
                ),
                DropdownButtonFormField<Map<String, dynamic>>(
                  initialValue: _plan,
                  decoration: const InputDecoration(labelText: 'Package'),
                  items: [
                    for (final plan in _plans)
                      DropdownMenuItem(
                        value: plan,
                        child: Text(
                          '${plan['name']} • ${formatNaira(plan['price'] as int)}',
                        ),
                      ),
                  ],
                  onChanged: _buying || !_purchaseAvailable
                      ? null
                      : (value) => setState(() => _plan = value),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed:
                      _verifying || _buying || !_available || _provider == null
                      ? null
                      : _verifySmartcard,
                  icon: _verifying
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.verified_user_outlined),
                  label: Text(
                    _verifying ? 'Verifying smartcard...' : 'Verify smartcard',
                  ),
                ),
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
                            'Verified subscriber',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _verifiedCustomer!['customer_name'] as String? ??
                                '',
                          ),
                          const Text('Verification expires after 10 minutes.'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed:
                        _buying ||
                            !widget.hasTransactionPin ||
                            !_purchaseAvailable ||
                            _plan == null
                        ? null
                        : _purchase,
                    icon: _buying
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.lock_outline),
                    label: Text(_buying ? 'Processing...' : 'Review payment'),
                  ),
                ],
              ],
            ),
          ),
  );
}

class _CableMessage extends StatelessWidget {
  const _CableMessage(this.message, {required this.warning});
  final String message;
  final bool warning;

  @override
  Widget build(BuildContext context) => MessageState(
    message,
    icon: warning ? Icons.error_outline : Icons.info_outline,
  );
}
