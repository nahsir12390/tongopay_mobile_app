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
  String? _error;
  String? _notice;
  String? _reference;
  Uri? _checkoutUrl;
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
    if (!RegExp(r'^\d{3,6}(\.\d{1,2})?$').hasMatch(rawAmount)) {
      setState(() => _error = 'Enter an amount between ₦100 and ₦500,000.');
      return;
    }
    final parts = rawAmount.split('.');
    final kobo =
        int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
    if (kobo < 10000 || kobo > 50000000) {
      setState(() => _error = 'Enter an amount between ₦100 and ₦500,000.');
      return;
    }
    setState(() {
      _initializing = true;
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
      title: 'Add money',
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
            if (_error != null) ...[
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

  List<Widget> _method() => [
    BalanceCard(amount: _balance ?? widget.balance),
    const SizedBox(height: 24),
    const SectionHeading('Online checkout'),
    const SizedBox(height: 8),
    if (_gateways.isEmpty && _error == null)
      const MessageState(
        'Online funding is unavailable for this account.',
        icon: Icons.credit_card_off_outlined,
      ),
    for (final gateway in _gateways) ...[
      FundingMethodCard(
        name: _providerName(gateway),
        selected: _gateway == gateway,
        onTap: _initializing ? null : () => setState(() => _gateway = gateway),
      ),
      const SizedBox(height: 8),
    ],
    if (_gateways.isNotEmpty) ...[
      const SizedBox(height: 8),
      TextField(
        controller: _amount,
        enabled: !_initializing,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          labelText: 'Amount to pay',
          prefixText: '₦ ',
          helperText: '₦100 to ₦500,000',
        ),
      ),
      const SizedBox(height: 16),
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
      SectionHeading(recovering ? 'Payment in progress' : 'Review funding'),
      const SizedBox(height: 8),
      Card(
        child: Padding(
          padding: AppTheme.pagePadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (recovering) const StatusLabel('pending'),
              SummaryLine('Payment method', 'Online checkout'),
              SummaryLine('Provider', _provider),
              if (_payableAmount case final int amount)
                SummaryLine('Amount to pay', formatNaira(amount)),
              if (_fundingFee case final int fee)
                SummaryLine('Funding fee', formatNaira(fee)),
              if (_walletAmount case final int credit)
                SummaryLine('Wallet credit', formatNaira(credit)),
              const SizedBox(height: 8),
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
      if (recovering)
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
        leading: const Icon(Icons.credit_card_outlined, color: tongoGreen),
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
