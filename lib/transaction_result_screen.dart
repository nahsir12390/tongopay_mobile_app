import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'app_components.dart';
import 'pending_bill_purchase.dart';
import 'purchase_submission.dart';
import 'support.dart';
import 'transactions.dart';

void showTransactionResult(
  BuildContext context, {
  required Transaction item,
  required TongoPayApi api,
  required String token,
  required Future<void> Function() refresh,
  required Widget freshForm,
  Future<void> Function()? onResolved,
}) {
  Navigator.of(context).pushReplacement<void, void>(
    MaterialPageRoute(
      builder: (_) => TransactionResultScreen(
        item: item,
        api: api,
        token: token,
        refresh: refresh,
        freshForm: freshForm,
        onResolved: onResolved,
      ),
    ),
  );
}

class TransactionResultScreen extends StatefulWidget {
  const TransactionResultScreen({
    super.key,
    required this.item,
    required this.api,
    required this.token,
    required this.refresh,
    required this.freshForm,
    this.onResolved,
    this.recoverOnOpen = false,
  });

  final Transaction item;
  final TongoPayApi api;
  final String token;
  final Future<void> Function() refresh;
  final Widget? freshForm;
  final bool recoverOnOpen;
  final Future<void> Function()? onResolved;

  @override
  State<TransactionResultScreen> createState() =>
      _TransactionResultScreenState();
}

class _TransactionResultScreenState extends State<TransactionResultScreen> {
  late final Transaction _item = {...widget.item};
  late final String _reference = _item['reference'] as String;
  bool _busy = false;
  int? _balance;
  String? _message;

  bool get _funding => _item['kind'] == 'deposit';
  bool get _success => ['successful', 'completed'].contains(_item['status']);
  bool get _failed =>
      ['failed', 'abandoned', 'reversed', 'refunded'].contains(_item['status']);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync(check: widget.recoverOnOpen);
    });
  }

  Future<void> _sync({bool check = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
      _balance = null;
    });
    try {
      if (check) {
        final ref = Uri.encodeComponent(_reference);
        try {
          final result = await widget.api.send(
            _funding ? 'POST' : 'GET',
            _funding ? 'wallet/deposits/$ref/verify' : 'purchases/$ref',
            token: widget.token,
            body: _funding ? const {} : null,
          );
          if (!mounted) return;
          if (_funding ||
              (result['found'] == true &&
                  result['reference'] == _reference &&
                  hasPurchaseStatus(result))) {
            setState(() => _item.addAll(result));
          } else {
            setState(
              () => _message =
                  'The transaction is not visible yet. Check again later.',
            );
          }
          if (_failed || _success) await widget.onResolved?.call();
        } on ApiFailure {
          if (mounted) {
            setState(
              () => _message =
                  'Status unavailable. Check again later using your reference.',
            );
          }
        }
      }
      await Future.wait([
        widget.refresh(),
        widget.api.send('GET', 'wallet', token: widget.token).then((wallet) {
          if (mounted) setState(() => _balance = wallet['balance'] as int?);
        }),
      ]);
    } on Exception {
      // Keep the balance unavailable when reconciliation fails.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openReceipt() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => ReceiptView(
        item: _item,
        api: widget.api,
        token: widget.token,
        onWalletUpdated: widget.refresh,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final color = _success
        ? const Color(0xFF15803D)
        : _failed
        ? const Color(0xFFDC2626)
        : const Color(0xFFB45309);
    final status = _success
        ? 'Successful'
        : _failed
        ? 'Failed'
        : _item['status'] == 'unknown'
        ? 'Unconfirmed'
        : 'Pending';
    final amount = _item['amount'];
    final face = _item['face_value'];
    final fee = _item['fee'];
    final total = _funding
        ? _item['total'] ?? amount
        : amount ?? _item['total'];
    final date = DateTime.tryParse('${_item['created_at'] ?? ''}')?.toLocal();
    final local = MaterialLocalizations.of(context);
    final service = '${_item['name'] ?? _item['service'] ?? 'Wallet funding'}';
    final payment = _funding
        ? '${_item['gateway'] ?? 'Online checkout'}'
        : 'TongoPay wallet';
    return Scaffold(
      backgroundColor: const Color(0xFFF5F9F8),
      appBar: AppBar(title: const Text('Transaction result')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.8, end: 1),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 420),
                builder: (_, scale, child) =>
                    Transform.scale(scale: scale, child: child),
                child: CircleAvatar(
                  radius: 48,
                  backgroundColor: color.withValues(alpha: .09),
                  child: CircleAvatar(
                    radius: 36,
                    backgroundColor: color.withValues(alpha: .15),
                    child: CircleAvatar(
                      radius: 26,
                      backgroundColor: color,
                      child: Icon(
                        _success
                            ? Icons.check
                            : _failed
                            ? Icons.close
                            : Icons.schedule,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _success
                  ? (_funding ? 'Wallet funded!' : 'Purchase successful!')
                  : _failed
                  ? 'Transaction unsuccessful'
                  : 'Awaiting confirmation',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (!_success)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _failed
                      ? 'The provider reported that this transaction did not complete.'
                      : _item['status'] == 'unknown'
                      ? 'TongoPay could not confirm whether the payment was received. Check this reference before repeating the same purchase.'
                      : 'Your transaction is pending. Check its status before repeating the same purchase.',
                  textAlign: TextAlign.center,
                ),
              ),
            if (amount is int)
              Text(
                formatNaira(amount),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            Center(
              child: Chip(
                label: Text(status, style: TextStyle(color: color)),
                backgroundColor: color.withValues(alpha: .09),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: Colors.white,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(switch (_item['service']) {
                        'airtime' => Icons.phone_android,
                        'data' => Icons.wifi,
                        'electricity' => Icons.bolt,
                        'cable' => Icons.tv,
                        _ => Icons.account_balance_wallet_outlined,
                      }, color: const Color(0xFF087F68)),
                      title: Text(service),
                    ),
                    if (_item['phone'] case final String recipient)
                      SummaryLine('Recipient', recipient),
                    if (face is int)
                      SummaryLine('Transaction amount', formatNaira(face)),
                    if (_funding && amount is int)
                      SummaryLine('Wallet credit', formatNaira(amount)),
                    if (fee is int)
                      SummaryLine(
                        fee < 0 ? 'Discount' : 'Service fee',
                        formatNaira(fee.abs()),
                      ),
                    SummaryLine('Payment method', payment),
                    if (date != null)
                      SummaryLine(
                        'Date and time',
                        '${local.formatMediumDate(date)} ${local.formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
                      ),
                    if (_item['provider_token'] case final String code
                        when code.isNotEmpty)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Electricity token'),
                        subtitle: SelectableText(code),
                      ),
                    if (!_funding && _item['status'] == 'failed')
                      const SummaryLine('Wallet reservation', 'Released'),
                    if (_item['status'] == 'refunded' ||
                        _item['status'] == 'reversed')
                      SummaryLine('Reversal status', '${_item['status']}'),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Reference'),
                      subtitle: SelectableText(_reference),
                      trailing: IconButton(
                        tooltip: 'Copy reference',
                        icon: const Icon(Icons.copy),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: _reference),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Reference copied')),
                            );
                          }
                        },
                      ),
                    ),
                    if (total is int)
                      SummaryLine(
                        _success ? 'Total paid' : 'Transaction total',
                        formatNaira(total),
                      ),
                  ],
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: const Text('Available wallet balance'),
              subtitle: Text(
                _balance != null
                    ? formatNaira(_balance!)
                    : _busy
                    ? 'Refreshing balance…'
                    : 'Balance unavailable',
              ),
            ),
            if (_message != null) Text(_message!),
            if (!_success && !_failed)
              FilledButton.icon(
                onPressed: _busy ? null : () => _sync(check: true),
                icon: const Icon(Icons.refresh),
                label: const Text('Check status'),
              ),
            OutlinedButton.icon(
              onPressed: _openReceipt,
              icon: const Icon(Icons.receipt_long_outlined),
              label: Text(
                _success ? 'View receipt' : 'View transaction details',
              ),
            ),
            if (_success)
              OutlinedButton.icon(
                icon: const Icon(Icons.share_outlined),
                label: const Text('Share receipt'),
                onPressed: () async {
                  final text =
                      'TongoPay\n$service\n$status\n${total is int ? formatNaira(total) : ''}\nReference: $_reference';
                  try {
                    await const MethodChannel('ng.tongopay/external')
                        .invokeMethod<void>('shareReceipt', text);
                  } on Exception {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Receipt copied')),
                      );
                    }
                  }
                },
              ),
            if (_failed)
              TextButton(
                onPressed: () => openSupport(context, reference: _reference),
                child: const Text('Get help'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(_success ? 'Done' : 'Back to home'),
            ),
            if (_success || !_funding)
              TextButton(
                onPressed: _busy
                    ? null
                    : () {
                        final form = widget.freshForm;
                        if (form == null) {
                          Navigator.pop(context);
                        } else {
                          Navigator.of(context).pushReplacement<void, void>(
                            MaterialPageRoute(builder: (_) => form),
                          );
                        }
                      },
                child: Text(
                  _funding ? 'Fund wallet again' : 'Make another purchase',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class PendingPurchaseLinks extends StatefulWidget {
  const PendingPurchaseLinks({
    super.key,
    required this.owner,
    required this.service,
    required this.api,
    required this.token,
    required this.refresh,
  });

  final int? owner;
  final String service;
  final TongoPayApi api;
  final String token;
  final Future<void> Function() refresh;

  @override
  State<PendingPurchaseLinks> createState() => _PendingPurchaseLinksState();
}

class _PendingPurchaseLinksState extends State<PendingPurchaseLinks> {
  late Future<Set<String>> _references = _load();

  Future<Set<String>> _load() async {
    final owner = widget.owner;
    if (owner == null) return {};
    return PendingBillPurchase.references(owner, widget.service);
  }

  Future<void> _open(String reference) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TransactionResultScreen(
          item: {
            'kind': 'purchase',
            'service': widget.service,
            'reference': reference,
            'status': 'unknown',
          },
          api: widget.api,
          token: widget.token,
          refresh: widget.refresh,
          freshForm: null,
          recoverOnOpen: true,
          onResolved: () => PendingBillPurchase.clear(
            widget.owner!,
            widget.service,
            reference,
          ),
        ),
      ),
    );
    if (mounted) setState(() => _references = _load());
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Set<String>>(
    future: _references,
    builder: (_, snapshot) {
      final references = snapshot.data;
      if (references == null || references.isEmpty) {
        return const SizedBox.shrink();
      }
      return ExpansionTile(
        title: Text('Track previous payments (${references.length})'),
        children: [
          for (final reference in references)
            ListTile(title: Text(reference), onTap: () => _open(reference)),
        ],
      );
    },
  );
}
