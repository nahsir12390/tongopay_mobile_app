import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import 'account.dart';
import 'account_settings.dart';
import 'biometric_settings.dart';
import 'api.dart';
import 'app_components.dart';
import 'app_theme.dart';
import 'dashboard.dart';
import 'transactions.dart';
import 'buy_airtime.dart';
import 'buy_cable.dart';
import 'buy_data.dart';
import 'buy_electricity.dart';
import 'device_session.dart';
import 'wallet_funding.dart';
import 'support.dart';

export 'app_theme.dart' show tongoInk, tongoMint, tongoGreen;

class CustomerHome extends StatefulWidget {
  const CustomerHome({
    super.key,
    this.api,
    this.token,
    this.protectWithDeviceAuth = false,
  }) : assert((api == null) == (token == null));

  final TongoPayApi? api;
  final String? token;
  final bool protectWithDeviceAuth;

  @override
  State<CustomerHome> createState() => _CustomerHomeState();
}

class _CustomerHomeState extends State<CustomerHome>
    with WidgetsBindingObserver {
  static const _backgroundLockDelay = Duration(seconds: 30);
  int _tab = 0;
  Map<String, dynamic>? _dashboard;
  bool _loading = false;
  Future<void>? _dashboardRequest;
  Timer? _pendingRefresh;
  bool _activityOpened = false;
  int _activityRevision = 0;
  bool _walletNeedsReconciliation = false;
  String? _error;
  DateTime? _backgroundedAt;
  bool _appLocked = false;
  bool? _balanceVisible;
  bool _savingVisibility = false;
  static const _storage = FlutterSecureStorage();

  String? get _visibilityKey {
    final id = (_dashboard?['user'] as Map<String, dynamic>?)?['id'];
    return id is int ? 'dashboard_balance_visible_$id' : null;
  }

  Future<void> _restoreVisibility() async {
    final key = _visibilityKey;
    String? value;
    try {
      if (key != null) value = await _storage.read(key: key);
    } on Exception {
      // The customer can still hide the balance for this session.
    }
    if (mounted && _balanceVisible == null) {
      setState(() => _balanceVisible = value != 'false');
    }
  }

  Future<void> _toggleBalance() async {
    if (_savingVisibility) return;
    final visible = !(_balanceVisible ?? (widget.api == null));
    setState(() => _balanceVisible = visible);
    final key = _visibilityKey;
    if (key == null) return;
    _savingVisibility = true;
    try {
      await _storage.write(key: key, value: visible.toString());
    } on Exception {
      // The selected visibility still applies while the app is open.
    } finally {
      _savingVisibility = false;
    }
  }

  void _openTransaction(Transaction item) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ReceiptView(
          item: item,
          api: widget.api!,
          token: widget.token!,
          onWalletUpdated: _refreshAfterTransaction,
        ),
      ),
    );
  }

  void _openFunding() {
    final user = _dashboard?['user'] as Map<String, dynamic>?;
    final wallet = _walletNeedsReconciliation
        ? null
        : _dashboard?['wallet'] as Map<String, dynamic>?;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => WalletFundingScreen(
          api: widget.api!,
          token: widget.token!,
          userId: user?['id'] as int? ?? 0,
          balance: wallet?['balance'] as int?,
          onViewActivity: () {
            final homeRoute = ModalRoute.of(context);
            if (homeRoute != null) {
              Navigator.of(context).popUntil((route) => route == homeRoute);
            }
            _selectTab(1);
          },
          onWalletUpdated: _refreshAfterTransaction,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.api != null) _refresh();
  }

  @override
  void dispose() {
    _pendingRefresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _backgroundedAt ??= DateTime.now();
      _pendingRefresh?.cancel();
      return;
    }
    if (state != AppLifecycleState.resumed) return;
    final backgroundedAt = _backgroundedAt;
    _backgroundedAt = null;
    if (backgroundedAt != null && widget.api != null) unawaited(_refresh());
    if (!widget.protectWithDeviceAuth ||
        backgroundedAt == null ||
        DateTime.now().difference(backgroundedAt) < _backgroundLockDelay ||
        _appLocked) {
      return;
    }
    setState(() => _appLocked = true);
    unawaited(_presentUnlockGate());
  }

  Future<void> _presentUnlockGate() async {
    bool passcodeOnly;
    try {
      passcodeOnly = await DeviceSession.passcodeOnly();
    } on Exception {
      passcodeOnly = true;
    }
    if (!mounted) return;
    if (passcodeOnly) {
      final navigator = Navigator.of(context);
      navigator.popUntil(
        (route) => route == ModalRoute.of(context) || route.isFirst,
      );
      if (navigator.canPop()) navigator.pop('lock');
      return;
    }
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _DeviceUnlockGate(
          onSignOut: () {
            final navigator = Navigator.of(context, rootNavigator: true);
            navigator.pop();
            navigator.pop('sign-out');
          },
        ),
      ),
    );
    if (mounted) setState(() => _appLocked = false);
  }

  Future<void> _refresh() => _dashboardRequest ??= _fetchDashboard()
      .whenComplete(() => _dashboardRequest = null);

  Map<String, Object?> _recentStatuses(Map<String, dynamic>? dashboard) => {
    for (final row
        in (dashboard?['recent_activity'] as List? ?? const [])
            .whereType<Map<String, dynamic>>())
      if (row['reference'] is String) row['reference'] as String: row['status'],
  };

  void _schedulePendingRefresh() {
    _pendingRefresh?.cancel();
    if (_backgroundedAt != null ||
        !_recentStatuses(_dashboard).containsValue('pending')) {
      return;
    }
    _pendingRefresh = Timer(const Duration(seconds: 15), () {
      if (mounted && _backgroundedAt == null) unawaited(_refresh());
    });
  }

  Future<void> _refreshAfterTransaction() async {
    await _dashboardRequest;
    if (!mounted) return;
    setState(() => _walletNeedsReconciliation = true);
    await _refresh();
    if (mounted) setState(() => _activityRevision++);
  }

  Future<void> _fetchDashboard() async {
    setState(() => _loading = true);
    try {
      final data = await widget.api!.send(
        'GET',
        'dashboard',
        token: widget.token,
      );
      if (!mounted) return;
      if (data['user'] is! Map<String, dynamic> ||
          data['wallet'] is! Map<String, dynamic> ||
          data['recent_activity'] is! List) {
        throw const ApiFailure(
          'TongoPay returned incomplete account information.',
        );
      }
      setState(() {
        final previous = _recentStatuses(_dashboard);
        final latest = _recentStatuses(data);
        if (previous.entries.any(
          (entry) =>
              entry.value == 'pending' &&
              latest.containsKey(entry.key) &&
              latest[entry.key] != 'pending',
        )) {
          _activityRevision++;
        }
        _dashboard = data;
        _walletNeedsReconciliation = false;
        _error = null;
      });
      if (_balanceVisible == null) unawaited(_restoreVisibility());
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      if (failure.status == 401 && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop('sign-out');
        return;
      }
      setState(() => _error = failure.message);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        _schedulePendingRefresh();
      }
    }
  }

  void _selectTab(int index) {
    setState(() {
      _tab = index;
      _activityOpened |= index == 1;
    });
    if (widget.api != null) unawaited(_refresh());
  }

  Future<void> _openAccountPage(String page) async {
    final api = widget.api;
    final token = widget.token;
    if (api == null || token == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => page == 'biometrics'
            ? BiometricSettingsScreen(
                api: widget.api!,
                token: widget.token!,
                user: _dashboard?['user'] as Map<String, dynamic>? ?? const {},
                rememberedSession: widget.protectWithDeviceAuth,
                hasPasscode: _dashboard?['has_app_passcode'] == true,
              )
            : AccountSettingsScreen(
                api: api,
                token: token,
                page: page,
                user: _dashboard?['user'] as Map<String, dynamic>? ?? const {},
                onSaved: _refresh,
              ),
      ),
    );
  }

  Future<void> _confirmSignOut() async {
    final shouldSignOut = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'You can sign back in to your TongoPay account anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (shouldSignOut == true && mounted) Navigator.of(context).pop('sign-out');
  }

  @override
  Widget build(BuildContext context) {
    final connected = widget.api != null;
    if (connected && _dashboard == null) {
      return AppScaffold(
        title: 'TongoPay',
        body: ListView(
          padding: AppTheme.pagePadding,
          children: [
            if (_loading)
              const LoadingSkeleton(label: 'Loading your account')
            else
              MessageState(
                _error ?? 'Could not load your account.',
                icon: Icons.cloud_off_outlined,
                action: 'Try again',
                onAction: _refresh,
              ),
          ],
        ),
      );
    }
    final user = _dashboard?['user'] as Map<String, dynamic>?;
    final wallet = _walletNeedsReconciliation
        ? null
        : _dashboard?['wallet'] as Map<String, dynamic>?;
    final recent =
        (_dashboard?['recent_activity'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        [];
    final pages = <Widget>[
      Dashboard(
        onSelectTab: _selectTab,
        username: user?['username'] as String? ?? 'demo',
        balance: connected ? (wallet?['balance'] as int?) : 0,
        balanceVisible: _balanceVisible ?? !connected,
        onToggleBalance: _toggleBalance,
        onAddMoney: connected ? _openFunding : () => _selectTab(2),
        onOpenTransaction: connected ? _openTransaction : null,
        recentActivity: recent,
        onRefresh: connected ? _refresh : null,
        onBuyData: connected
            ? () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BuyDataScreen(
                    api: widget.api!,
                    token: widget.token!,
                    user: user ?? const {},
                    balance: wallet?['balance'] as int?,
                    hasTransactionPin:
                        _dashboard?['has_transaction_pin'] == true,
                    onOpenTransactionPin: () async {
                      await _openAccountPage('transaction-pin');
                      return _dashboard?['has_transaction_pin'] == true;
                    },
                    onPurchased: _refreshAfterTransaction,
                    onAddMoney: _openFunding,
                  ),
                ),
              )
            : null,
        onBuyAirtime: connected
            ? () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BuyAirtimeScreen(
                    api: widget.api!,
                    token: widget.token!,
                    user: user ?? const {},
                    balance: wallet?['balance'] as int?,
                    hasTransactionPin:
                        _dashboard?['has_transaction_pin'] == true,
                    onOpenTransactionPin: () async {
                      await _openAccountPage('transaction-pin');
                      return _dashboard?['has_transaction_pin'] == true;
                    },
                    onPurchased: _refreshAfterTransaction,
                    onAddMoney: _openFunding,
                  ),
                ),
              )
            : null,
        onBuyElectricity: connected
            ? () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BuyElectricityScreen(
                    api: widget.api!,
                    token: widget.token!,
                    userId: user?['id'] as int? ?? 0,
                    hasTransactionPin:
                        _dashboard?['has_transaction_pin'] == true,
                    onPurchased: _refreshAfterTransaction,
                    onAddMoney: _openFunding,
                  ),
                ),
              )
            : null,
        onBuyCable: connected
            ? () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BuyCableScreen(
                    api: widget.api!,
                    token: widget.token!,
                    userId: user?['id'] as int? ?? 0,
                    hasTransactionPin:
                        _dashboard?['has_transaction_pin'] == true,
                    onPurchased: _refreshAfterTransaction,
                    onAddMoney: _openFunding,
                  ),
                ),
              )
            : null,
        error: _error,
      ),
      if (connected && _activityOpened)
        ActivityPage(
          key: ValueKey(_activityRevision),
          api: widget.api!,
          token: widget.token!,
          onOpen: _openTransaction,
          onBrowse: () => _selectTab(0),
        )
      else
        const PreviewPage(title: 'Transactions', icon: Icons.history),
      if (connected)
        RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            key: const PageStorageKey('wallet-scroll'),
            padding: AppTheme.pagePadding,
            children: [
              const SectionHeading('Wallet', page: true),
              const SizedBox(height: 12),
              BalanceCard(
                amount: wallet?['balance'] as int?,
                visible: _balanceVisible ?? false,
                onToggle: _toggleBalance,
                onAdd: _openFunding,
                onHistory: () => _selectTab(1),
              ),
              if (_balanceVisible == true && wallet?['funded'] is int) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: AppTheme.pagePadding,
                    child: SummaryLine(
                      'Total funded',
                      formatNaira(wallet!['funded'] as int),
                    ),
                  ),
                ),
              ],
              if (wallet?['domain'] == 'test')
                const MessageState(
                  'Test wallet. Separate from live funds.',
                  icon: Icons.science_outlined,
                ),
              const SizedBox(height: 24),
              const SectionHeading('Funding methods'),
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.credit_card_outlined,
                    color: tongoGreen,
                  ),
                  title: const Text('Online checkout'),
                  subtitle: const Text('See available payment providers'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _openFunding,
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeading('Recent wallet activity'),
              const SizedBox(height: 8),
              if (recent.any((item) => item['kind'] != 'purchase'))
                TransactionList(
                  items: recent
                      .where((item) => item['kind'] != 'purchase')
                      .toList(),
                  onOpen: _openTransaction,
                )
              else
                MessageState(
                  'No recent wallet activity to show.',
                  icon: Icons.receipt_long_outlined,
                  action: 'View transactions',
                  onAction: () => _selectTab(1),
                ),
              if (_error != null)
                MessageState(
                  'Could not refresh your wallet. Showing the last available balance.',
                  icon: Icons.cloud_off_outlined,
                  action: 'Try again',
                  onAction: _refresh,
                ),
            ],
          ),
        )
      else
        const PreviewPage(
          title: 'Wallet',
          icon: Icons.account_balance_wallet_outlined,
        ),
      if (connected)
        AccountPage(
          user: user ?? const {},
          domain: wallet?['domain'] as String? ?? 'live',
          hasTransactionPin: _dashboard?['has_transaction_pin'] == true,
          hasAppPasscode: _dashboard?['has_app_passcode'] == true,
          onOpenPage: _openAccountPage,
          onSignOut: _confirmSignOut,
          whatsappCommunity: whatsappCommunityUri(_dashboard?['support']),
        )
      else
        const PreviewPage(title: 'Account', icon: Icons.person_outline),
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Stack(
              fit: StackFit.expand,
              children: [IndexedStack(index: _tab, children: pages)],
            ),
          ),
        ),
      ),
      floatingActionButton:
          connected &&
              !_appLocked &&
              whatsappSupportUri(_dashboard?['support']) != null
          ? FloatingActionButton(
              heroTag: 'customer-support',
              tooltip: 'Chat with WhatsApp support',
              backgroundColor: const Color(0xFF128C4A),
              foregroundColor: Colors.white,
              onPressed: () => openExternalLink(
                context,
                whatsappSupportUri(_dashboard?['support'])!,
              ),
              child: const Icon(Icons.chat_outlined),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        animationDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        height: MediaQuery.textScalerOf(context).scale(12) > 18 ? 80 : 68,
        selectedIndex: _tab,
        onDestinationSelected: _selectTab,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(icon: Icon(Icons.history), label: 'Activity'),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'Wallet',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Account',
          ),
        ],
      ),
    );
  }
}

class _DeviceUnlockGate extends StatefulWidget {
  const _DeviceUnlockGate({required this.onSignOut});

  final VoidCallback onSignOut;

  @override
  State<_DeviceUnlockGate> createState() => _DeviceUnlockGateState();
}

class _DeviceUnlockGateState extends State<_DeviceUnlockGate> {
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _unlock();
  }

  Future<void> _unlock() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (await DeviceSession.authenticate() && mounted) {
        Navigator.of(context).pop();
      } else if (mounted) {
        setState(
          () => _error = 'Authentication was cancelled. Try again to continue.',
        );
      }
    } on Exception {
      if (mounted) {
        setState(
          () => _error = 'Device unlock is unavailable. Try again or sign out.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: Scaffold(
      backgroundColor: const Color(0xFFF0F8F4),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 48, color: tongoGreen),
                const SizedBox(height: 14),
                const Text(
                  'TongoPay is locked',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Unlock with your fingerprint, face, or device PIN to continue.',
                  textAlign: TextAlign.center,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFB42318)),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _busy ? null : _unlock,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.fingerprint),
                  label: Text(_busy ? 'Unlocking...' : 'Unlock TongoPay'),
                ),
                TextButton(
                  onPressed: _busy ? null : widget.onSignOut,
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class PreviewPage extends StatelessWidget {
  const PreviewPage({super.key, required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Icon(icon, color: tongoGreen, size: 36),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
          'This screen will connect to your TongoPay account in a later phase.',
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
