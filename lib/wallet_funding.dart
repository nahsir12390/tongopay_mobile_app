import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'app_components.dart';
import 'app_theme.dart';
import 'support.dart';
import 'transaction_result_screen.dart';

class WalletFundingScreen extends StatefulWidget {
  const WalletFundingScreen({
    super.key,
    required this.api,
    required this.token,
    required this.userId,
    required this.balance,
    required this.onViewActivity,
    required this.onWalletUpdated,
  });

  final TongoPayApi api;
  final String token;
  final int userId;
  final int? balance;
  final VoidCallback onViewActivity;
  final Future<void> Function() onWalletUpdated;

  @override
  State<WalletFundingScreen> createState() => _WalletFundingScreenState();
}

class _WalletFundingScreenState extends State<WalletFundingScreen>
    with WidgetsBindingObserver {
  static const _secureStorage = FlutterSecureStorage();
  final _amount = TextEditingController();
  List<String> _gateways = [];
  String? _gateway;
  int? _balance;
  int? _minimum;
  int? _maximum;
  bool? _bankTransferAvailable;
  bool _testMode = false;
  List<Map<String, dynamic>> _bankAccounts = [];
  String? _error;
  String? _notice;
  String? _reference;
  Uri? _checkoutUrl;
  int? _requestedAmount;
  int? _walletAmount;
  int? _fundingFee;
  int? _payableAmount;
  bool _loading = true;
  Future<void>? _walletRequest;
  bool _initializing = false;
  bool _checking = false;
  bool _checkoutLaunched = false;
  bool _openingCheckout = false;
  bool _restored = false;
  bool _returningFromBankSetup = false;

  String get _provider => _providerName(_gateway);

  static String _providerName(String? gateway) => switch (gateway) {
    'paystack' => 'Paystack',
    'monnify' => 'Monnify',
    _ => 'Payment provider',
  };

  Uri? _safeCheckout(Object? value) {
    if (value is! String) return null;
    final url = Uri.tryParse(value);
    return url != null &&
            url.scheme == 'https' &&
            url.userInfo.isEmpty &&
            (!url.hasPort || url.port == 443) &&
            _trustedCheckoutHost(url.host)
        ? url
        : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restorePendingCheckout().then((_) => _loadWallet());
  }

  String get _pendingStorageKey => 'pending_wallet_funding_${widget.userId}';

  Future<void> _restorePendingCheckout() async {
    try {
      final raw = await _secureStorage.read(key: _pendingStorageKey);
      if (raw == null || !mounted) return;
      final saved = jsonDecode(raw);
      if (saved is! Map<String, dynamic>) throw const FormatException();
      final reference = saved['reference'];
      final checkout = _safeCheckout(saved['checkout_url']);
      final walletAmount = saved['wallet_amount'];
      final fee = saved['funding_fee'];
      final payable = saved['payable_amount'];
      final gateway = saved['gateway'];
      if (reference is! String || reference.isEmpty) {
        throw const FormatException();
      }
      setState(() {
        _reference = reference;
        _checkoutUrl = checkout;
        _requestedAmount = saved['requested_amount'] is int
            ? saved['requested_amount'] as int
            : null;
        _walletAmount = walletAmount is int ? walletAmount : null;
        _fundingFee = fee is int ? fee : null;
        _payableAmount = payable is int ? payable : null;
        if (gateway is String) _gateway = gateway;
        _restored = true;
      });
    } on FormatException {
      try {
        await _secureStorage.delete(key: _pendingStorageKey);
      } on Exception {
        // Ignore corrupt or unavailable local storage; keep wallet screen usable.
      }
    } on Exception {
      if (mounted) {
        setState(
          () => _error = 'Could not restore the saved checkout on this device.',
        );
      }
    }
  }

  Future<void> _savePendingCheckout() async {
    final checkout = _checkoutUrl;
    final reference = _reference;
    if (reference == null) return;
    await _secureStorage.write(
      key: _pendingStorageKey,
      value: jsonEncode({
        'reference': reference,
        'checkout_url': checkout?.toString(),
        'wallet_amount': _walletAmount,
        'requested_amount': _requestedAmount,
        'funding_fee': _fundingFee,
        'payable_amount': _payableAmount,
        'gateway': _gateway,
      }),
    );
  }

  Future<void> _clearPendingCheckout() =>
      _secureStorage.delete(key: _pendingStorageKey);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _amount.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _checkoutLaunched &&
        _reference != null &&
        !_checking) {
      _checkoutLaunched = false;
      _checkPayment();
    }
    if (state == AppLifecycleState.resumed && _returningFromBankSetup) {
      _returningFromBankSetup = false;
      _loadWallet();
    }
  }

  Future<void> _loadWallet() => _walletRequest ??= _fetchWallet().whenComplete(
    () => _walletRequest = null,
  );

  Future<void> _fetchWallet() async {
    try {
      final result = await widget.api.send(
        'GET',
        'wallet',
        token: widget.token,
      );
      if (!mounted) return;
      final gateways =
          (result['gateways'] as List?)
              ?.whereType<String>()
              .where((gateway) => gateway == 'paystack' || gateway == 'monnify')
              .toList() ??
          [];
      setState(() {
        _gateways = gateways;
        final limits = result['funding_limits'];
        _minimum = limits is Map && limits['minimum'] is int
            ? limits['minimum'] as int
            : null;
        _maximum = limits is Map && limits['maximum'] is int
            ? limits['maximum'] as int
            : null;
        final availability = result['bank_transfer_available'];
        _bankTransferAvailable = availability is bool ? availability : null;
        _testMode = result['domain'] == 'test';
        _bankAccounts =
            (result['bank_accounts'] as List?)
                ?.whereType<Map<String, dynamic>>()
                .where(
                  (bank) =>
                      ['bank_name', 'account_name', 'account_number'].every(
                        (key) =>
                            bank[key] is String &&
                            (bank[key] as String).trim().isNotEmpty,
                      ),
                )
                .toList() ??
            [];
        if (result['balance'] is int) _balance = result['balance'] as int;
        if (!gateways.contains(_gateway) && _reference == null) {
          _gateway = gateways.firstOrNull;
        }
        _loading = false;
      });
    } on ApiFailure catch (failure) {
      if (mounted) {
        setState(() {
          _error = failure.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _initializeCheckout() async {
    if (_initializing || _checking || _reference != null || _gateway == null) {
      return;
    }
    final rawAmount = _amount.text.trim();
    final kobo = _parseAmount(rawAmount);
    if (kobo == null || !_withinLimits(kobo)) {
      setState(
        () => _error = 'Enter a valid funding amount. ${_limitsLabel ?? ''}'
            .trim(),
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _initializing = true;
      _requestedAmount = kobo;
      _error = null;
      _notice = null;
      _restored = false;
    });
    try {
      final result = await widget.api.send(
        'POST',
        'wallet/fund',
        token: widget.token,
        body: {'amount': rawAmount, 'gateway': _gateway!},
      );
      final url = _safeCheckout(result['authorization_url']);
      final reference = result['reference'];
      if (reference is! String || reference.isEmpty) {
        throw const ApiFailure(
          'Checkout details are unavailable. Check your transactions before trying again.',
        );
      }
      if (!mounted) return;
      final walletAmount = result['wallet_amount'];
      final fee = result['funding_fee'];
      final payable = result['payable_amount'];
      final hasQuote =
          walletAmount is int &&
          fee is int &&
          payable is int &&
          walletAmount > 0 &&
          fee >= 0 &&
          payable == walletAmount + fee;
      setState(() {
        _reference = reference;
        _checkoutUrl = hasQuote ? url : null;
        _walletAmount = walletAmount is int ? walletAmount : null;
        _fundingFee = fee is int ? fee : null;
        _payableAmount = payable is int ? payable : null;
        if (_checkoutUrl == null) {
          _error = 'Secure checkout is unavailable. Check the payment status or contact support with your reference.';
        }
      });
      await _savePendingCheckout();
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } on Exception {
      if (mounted) {
        setState(
          () => _error = 'Checkout is ready, but could not be saved on this device. Keep this screen open and use the payment reference if you need support.',
        );
      }
    } finally {
      if (mounted) setState(() => _initializing = false);
    }
  }

  bool _trustedCheckoutHost(String host) {
    final normalized = host.toLowerCase();
    return normalized == 'paystack.com' ||
        normalized.endsWith('.paystack.com') ||
        normalized == 'monnify.com' ||
        normalized.endsWith('.monnify.com');
  }

  Future<void> _openCheckout() async {
    final url = _checkoutUrl;
    if (url == null || _openingCheckout || _checking) return;
    setState(() => _openingCheckout = true);
    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      if (launched) {
        setState(() {
          _checkoutLaunched = true;
          _notice = 'Complete payment with the provider, then return here to check the result.';
        });
      } else {
        setState(
          () => _error = 'Could not open the payment provider. Try again.',
        );
      }
    } on Exception {
      if (mounted) {
        setState(
          () => _error = 'Could not open the payment provider. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _openingCheckout = false);
    }
  }

  Future<void> _cancelCheckout(String reference) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel checkout?'),
        content: const Text(
          'Cancel only if you haven’t paid. If you already paid, check the payment status.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep checkout'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel checkout'),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirm != true ||
        _reference != reference ||
        _checking ||
        _initializing ||
        _openingCheckout) {
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final result = await widget.api.send(
        'POST',
        'wallet/deposits/${Uri.encodeComponent(reference)}/abandon',
        token: widget.token,
        body: const {'confirm_no_payment': '1'},
      );
      if (!mounted) return;
      if (!['abandoned', 'failed'].contains(result['status'])) {
        setState(() => _error = 'Check the payment status before continuing.');
        return;
      }
      await _clearPendingCheckout();
      if (!mounted) return;
      setState(() {
        _reference = null;
        _checkoutUrl = null;
        _requestedAmount = null;
        _walletAmount = null;
        _fundingFee = null;
        _payableAmount = null;
        _notice = null;
        _restored = false;
        _amount.clear();
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Checkout closed')));
      await _loadWallet();
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } on Exception {
      if (mounted) {
        setState(
          () => _error = 'Could not clear this checkout on your device.',
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _checkPayment() async {
    final reference = _reference;
    if (reference == null || _checking || _initializing || _openingCheckout) {
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final result = await widget.api.send(
        'POST',
        'wallet/deposits/${Uri.encodeComponent(reference)}/verify',
        token: widget.token,
        body: const {},
      );
      if (!mounted) return;
      final status = result['status'] as String? ?? 'pending';
      if (['completed', 'failed', 'abandoned'].contains(status)) {
        try {
          await _clearPendingCheckout();
        } on Exception {
          // A storage failure does not change the server-confirmed outcome.
        }
      }
      if (mounted) _showFundingResult(reference, status, result);
    } on ApiFailure {
      if (mounted) _showFundingResult(reference, 'pending', const {});
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _showFundingResult(
    String reference,
    String status,
    Map<String, dynamic> result,
  ) {
    final owner = widget.userId;
    showTransactionResult(
      context,
      item: {
        ...result,
        'reference': reference,
        'kind': 'deposit',
        'status': status,
        'amount': _walletAmount,
        'fee': _fundingFee,
        'total': _payableAmount,
        'gateway': _gateway,
      },
      api: widget.api,
      token: widget.token,
      refresh: widget.onWalletUpdated,
      freshForm: widget,
      onResolved: () =>
          _secureStorage.delete(key: 'pending_wallet_funding_$owner'),
    );
  }

  Future<void> _copyReference(String reference) async {
    await Clipboard.setData(ClipboardData(text: reference));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Reference copied')));
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_initializing,
    child: AppScaffold(
      title: 'Fund wallet',
      body: RefreshIndicator(
        onRefresh: _loadWallet,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: AppTheme.pagePadding,
          children: [
            if (_loading)
              const LoadingSkeleton(label: 'Loading wallet funding')
            else if (_reference case final reference?)
              ..._review(reference)
            else
              ..._method(),
            if (_error != null && _reference == null) ...[
              const SizedBox(height: 12),
              MessageState(
                _error!,
                icon: Icons.error_outline,
                action: _reference == null && _gateways.isEmpty
                    ? 'Try again'
                    : null,
                onAction: _loadWallet,
              ),
            ],
          ],
        ),
      ),
    ),
  );

  int? _parseAmount(String value) {
    if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(value)) return null;
    final parts = value.split('.');
    final kobo =
        int.parse(parts[0]) * 100 +
        (parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0);
    return kobo > 0 ? kobo : null;
  }

  bool _withinLimits(int kobo) =>
      kobo >= (_minimum ?? 0) && (_maximum == null || kobo <= _maximum!);

  String? get _limitsLabel => _minimum != null && _maximum != null
      ? 'Minimum ${formatNaira(_minimum!)} · Maximum ${formatNaira(_maximum!)}'
      : null;

  Future<void> _shareBank(Map<String, dynamic> account) async {
    final details =
        '${account['bank_name']}\n${account['account_name']}\n${account['account_number']}';
    try {
      await const MethodChannel('ng.tongopay/external')
          .invokeMethod<void>('shareReceipt', details);
    } on Exception {
      await _copyBank(details, 'Account details copied');
    }
  }

  Future<void> _copyBank(String value, String message) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Widget _bankTransfer() => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: AppTheme.pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.account_balance_outlined, color: tongoGreen),
            title: Text('Bank transfer'),
            subtitle: Text('Monnify dedicated account'),
          ),
          if (_testMode)
            const Text('Test mode. Use the Monnify simulator for transfers.'),
          if (_bankAccounts.isEmpty) ...[
            const Text(
              'Create or manage your dedicated account on TongoPay web.',
            ),
            OutlinedButton.icon(
              onPressed: () {
                _returningFromBankSetup = true;
                openExternalLink(context, widget.api.walletWebUri);
              },
              icon: const Icon(Icons.open_in_new),
              label: Text(
                _bankTransferAvailable == null
                    ? 'View accounts on web'
                    : 'Set up bank account',
              ),
            ),
            TextButton(
              onPressed: _loadWallet,
              child: const Text('Refresh bank accounts'),
            ),
          ],
          if (_bankAccounts.isNotEmpty) _bankDetails(_bankAccounts.first),
          if (_bankAccounts.length > 1)
            ExpansionTile(
              key: const PageStorageKey('additional-funding-banks'),
              tilePadding: EdgeInsets.zero,
              title: const Text('More bank accounts'),
              children: [
                for (final bank in _bankAccounts.skip(1)) _bankDetails(bank),
              ],
            ),
        ],
      ),
    ),
  );

  Widget _bankDetails(Map<String, dynamic> bank) => Container(
    margin: const EdgeInsets.symmetric(vertical: 6),
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
    decoration: BoxDecoration(
      color: const Color(0xFFF0F8F5),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFDDEBE5)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          bank['bank_name'] as String,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(bank['account_name'] as String),
        const SizedBox(height: 6),
        Text(
          bank['account_number'] as String,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
            color: const Color(0xFF092F38),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => _copyBank(
                bank['account_number'] as String,
                'Account number copied',
              ),
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Copy number'),
            ),
            TextButton.icon(
              onPressed: () => _shareBank(bank),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share details'),
            ),
          ],
        ),
      ],
    ),
  );

  List<Widget> _method() => [
    Card(
      color: const Color(0xFF092F38),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Expanded(
                  child: Text(
                    'Available balance',
                    style: TextStyle(color: Color(0xFF6EE7B7)),
                  ),
                ),
                Icon(
                  Icons.account_balance_wallet_outlined,
                  color: Color(0xFF6EE7B7),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              _balance == null && widget.balance == null
                  ? 'Unavailable'
                  : formatNaira((_balance ?? widget.balance)!),
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    ),
    if (_bankTransferAvailable != false || _bankAccounts.isNotEmpty) ...[
      const SizedBox(height: 20),
      _bankTransfer(),
    ],
    const SizedBox(height: 24),
    const SectionHeading('Online checkout'),
    const SizedBox(height: 8),
    if (_gateways.isEmpty && _error == null)
      const MessageState(
        'Online funding is unavailable for this account.',
        icon: Icons.credit_card_off_outlined,
      ),
    if (_gateways.isNotEmpty) ...[
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: AppTheme.pagePadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _amount,
                enabled: !_initializing,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Funding amount',
                  prefixText: '₦ ',
                  helperText: _limitsLabel,
                  helperMaxLines: 2,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth < 260 ? 2 : 3;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final amount in const [
                        500,
                        1000,
                        2000,
                        5000,
                        10000,
                        20000,
                      ])
                        SizedBox(
                          width:
                              (constraints.maxWidth - (columns - 1) * 8) /
                              columns,
                          child: ChoiceChip(
                            label: Text(
                              formatNaira(amount * 100).split('.').first,
                            ),
                            selected:
                                _parseAmount(_amount.text.trim()) ==
                                amount * 100,
                            onSelected:
                                _initializing || !_withinLimits(amount * 100)
                                ? null
                                : (_) {
                                    FocusScope.of(context).unfocus();
                                    setState(() {
                                      _amount.text = '$amount';
                                      _error = null;
                                    });
                                  },
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),
      const SectionHeading('Payment gateway'),
      const SizedBox(height: 8),
      for (final gateway in _gateways) ...[
        FundingMethodCard(
          name: _providerName(gateway),
          selected: _gateway == gateway,
          onTap: _initializing
              ? null
              : () => setState(() => _gateway = gateway),
        ),
        const SizedBox(height: 6),
      ],
      const SizedBox(height: 10),
      FilledButton.icon(
        onPressed: _initializing ? null : _initializeCheckout,
        icon: const Icon(Icons.lock_outline),
        label: Text(_initializing ? 'Preparing review…' : 'Review funding'),
      ),
      if (_initializing)
        const LinearProgressIndicator(
          semanticsLabel: 'Preparing funding review',
        ),
    ],
  ];

  List<Widget> _review(String reference) {
    final recovering = _restored || _checkoutLaunched || _notice != null;
    return [
      Container(
        padding: AppTheme.pagePadding,
        decoration: BoxDecoration(
          color: const Color(0xFF092F38),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.account_balance_wallet_outlined,
              color: Color(0xFF6EE7B7),
            ),
            const SizedBox(height: 12),
            Text(
              recovering ? 'Payment in progress' : 'Review funding',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: Colors.white),
            ),
            if (_payableAmount case final int amount) ...[
              const SizedBox(height: 4),
              Text(
                formatNaira(amount),
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Text(
                'Total payable',
                style: TextStyle(color: Color(0xFFBFE9DF)),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: AppTheme.pagePadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Payment details',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (recovering) const StatusLabel('pending'),
                ],
              ),
              const SizedBox(height: 8),
              SummaryLine('Provider', _provider),
              if (_fundingFee case final int fee)
                SummaryLine('Funding fee', formatNaira(fee)),
              if (_requestedAmount case final int requested)
                SummaryLine('Funding amount', formatNaira(requested)),
              if (_walletAmount case final int credit)
                SummaryLine('Wallet credit', formatNaira(credit)),
              const Divider(height: 24),
              Text(
                'Reference ${reference.length > 10 ? '…${reference.substring(reference.length - 10)}' : reference}',
              ),
              TextButton.icon(
                onPressed: () => _copyReference(reference),
                icon: const Icon(Icons.copy_outlined),
                label: const Text('Copy reference'),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (_error case final String error)
        MessageState(error, icon: Icons.error_outline)
      else if (recovering)
        MessageState(
          _notice ?? 'Check this payment before starting another checkout.',
          icon: Icons.info_outline,
        ),
      const SizedBox(height: 8),
      if (_checkoutUrl != null)
        FilledButton.icon(
          onPressed: _initializing || _checking || _openingCheckout
              ? null
              : _openCheckout,
          icon: const Icon(Icons.open_in_new),
          label: Text(
            recovering ? 'Resume checkout' : 'Continue to secure checkout',
          ),
        ),
      if (_checkoutUrl != null) const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _initializing || _checking || _openingCheckout
            ? null
            : _checkPayment,
        icon: const Icon(Icons.refresh),
        label: Text(_checking ? 'Checking payment…' : 'Check status'),
      ),
      if (_checking)
        const LinearProgressIndicator(
          semanticsLabel: 'Verifying payment with the provider',
        ),
      TextButton(
        onPressed: _initializing || _checking || _openingCheckout
            ? null
            : () => _cancelCheckout(reference),
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.error,
        ),
        child: const Text('Cancel checkout'),
      ),
      TextButton(
        onPressed: () => openSupport(context, reference: reference),
        child: const Text('Contact support'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Return to wallet'),
      ),
    ];
  }
}

class FundingMethodCard extends StatelessWidget {
  const FundingMethodCard({
    super.key,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    color: selected ? AppTheme.tint : null,
    child: Semantics(
      selected: selected,
      child: ListTile(
        leading: Image.asset(
          'assets/${name.toLowerCase()}.png',
          width: 26,
          height: 26,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) =>
              const Icon(Icons.credit_card_outlined, color: tongoGreen),
        ),
        title: Text(name),
        trailing: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_off,
          color: tongoGreen,
        ),
        onTap: onTap,
      ),
    ),
  );
}
