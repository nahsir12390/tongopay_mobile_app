import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'app_components.dart';
import 'app_theme.dart';
import 'support.dart';

typedef Transaction = Map<String, dynamic>;

DateTime? transactionDate(Transaction item) =>
    DateTime.tryParse(item['created_at']?.toString() ?? '')?.toLocal();

String transactionTitle(Transaction item) => switch (item['kind']) {
  'deposit' => 'Wallet funding',
  'adjustment' => (item['reason'] as String?) ?? 'Wallet adjustment',
  _ => (item['name'] as String?) ?? 'Purchase',
};

IconData _serviceIcon(Transaction item) => switch (item['kind']) {
  'deposit' => Icons.account_balance_wallet_outlined,
  'adjustment' => Icons.tune,
  _ => switch (item['service']) {
    'electricity' => Icons.bolt_outlined,
    'cable' => Icons.tv_outlined,
    'airtime' => Icons.phone_android,
    _ => Icons.wifi,
  },
};

String _provider(Transaction item) => switch (item['gateway']) {
  'paystack' => 'Paystack',
  'monnify' => 'Monnify',
  _ => '',
};

String _maskedRecipient(Transaction item) {
  final recipient = item['phone']?.toString() ?? '';
  if (recipient.isEmpty) return '';
  return recipient.length <= 4
      ? '••••'
      : '•••• ${recipient.substring(recipient.length - 4)}';
}

class TransactionRow extends StatelessWidget {
  const TransactionRow({super.key, required this.item, required this.onTap});

  final Transaction item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final status = item['status'] as String?;
    final settled = StatusLabel.confirmed(status);
    final adjustment = item['kind'] == 'adjustment';
    final amount = item['amount'];
    final subtitle = item['kind'] == 'deposit'
        ? _provider(item)
        : _maskedRecipient(item);
    final amountWidget = amount is int
        ? MoneyText(
            item['kind'] == 'purchase' && settled ? -amount : amount,
            credit: (item['kind'] == 'deposit' && settled) || adjustment,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: item['kind'] == 'deposit' && settled
                  ? AppTheme.success
                  : null,
            ),
          )
        : const Text('Amount unavailable');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: AppTheme.tint,
              foregroundColor: tongoInk,
              child: Icon(_serviceIcon(item), size: 20),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final text = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        transactionTitle(item),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          style: const TextStyle(color: AppTheme.secondary),
                        ),
                      if (!adjustment) StatusLabel(status),
                    ],
                  );
                  return constraints.maxWidth < 210 ||
                          MediaQuery.textScalerOf(context).scale(14) > 19
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            text,
                            const SizedBox(height: 4),
                            Align(
                              alignment: Alignment.centerRight,
                              child: amountWidget,
                            ),
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: text),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: amountWidget,
                              ),
                            ),
                          ],
                        );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TransactionList extends StatelessWidget {
  const TransactionList({
    super.key,
    required this.items,
    required this.onOpen,
    this.groupByDate = false,
  });

  final List<Transaction> items;
  final ValueChanged<Transaction> onOpen;
  final bool groupByDate;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Transaction>>{};
    for (final item in items) {
      final date = transactionDate(item);
      final label = !groupByDate
          ? ''
          : date == null
          ? 'Date unavailable'
          : MaterialLocalizations.of(context).formatFullDate(date);
      groups.putIfAbsent(label, () => []).add(item);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in groups.entries) ...[
          if (group.key.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 8),
              child: Text(
                group.key,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var index = 0; index < group.value.length; index++) ...[
                  if (index > 0) const Divider(indent: 56),
                  TransactionRow(
                    item: group.value[index],
                    onTap: () => onOpen(group.value[index]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class ActivityPage extends StatefulWidget {
  const ActivityPage({
    super.key,
    required this.api,
    required this.token,
    required this.onOpen,
    required this.onBrowse,
  });

  final TongoPayApi api;
  final String token;
  final ValueChanged<Transaction> onOpen;
  final VoidCallback onBrowse;

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  static const _filters = {
    'all': 'All',
    'purchase': 'Purchases',
    'deposit': 'Funding',
    'adjustment': 'Adjustments',
  };
  final _pages = <String, ({List<Transaction> rows, String? cursor})>{};
  final _search = TextEditingController();
  String _filter = 'all';
  bool _busy = false;
  bool _retryAppend = false;
  String? _error;

  List<String> get _kinds =>
      _filter == 'all' ? _filters.keys.skip(1).toList() : [_filter];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool append = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final kinds = _kinds.where(
        (kind) => !append || _pages[kind]?.cursor != null,
      );
      final responses = await Future.wait(
        kinds.map((kind) async {
          final previous = append ? _pages[kind] : null;
          final cursor = previous?.cursor;
          final query = Uri(queryParameters: {'kind': kind, 'cursor': ?cursor})
              .query;
          final response = await widget.api.send(
            'GET',
            'transactions?$query',
            token: widget.token,
          );
          final rows = response['data'];
          if (rows is! List) {
            throw const ApiFailure('Could not read transaction history.');
          }
          return MapEntry(kind, (
            rows: [
              ...?previous?.rows,
              for (final row in rows.whereType<Transaction>())
                {...row, 'kind': kind},
            ],
            cursor: response['next_cursor'] as String?,
          ));
        }),
      );
      if (!mounted) return;
      setState(() {
        _pages.addEntries(responses);
        _error = null;
      });
    } on ApiFailure catch (failure) {
      if (mounted) {
        setState(() {
          _error = failure.message;
          _retryAppend = append;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = _kinds.map((kind) => _pages[kind]).nonNulls.toList();
    final rows = pages.expand((page) => page.rows).toList();
    final terms = _search.text.trim().toLowerCase().split(RegExp(r'\s+'));
    final searching = _search.text.trim().isNotEmpty;
    final canLoadMore = pages.any((page) => page.cursor != null);
    if (_filter == 'all') {
      final dates =
          pages
              .where((page) => page.cursor != null && page.rows.isNotEmpty)
              .map((page) => transactionDate(page.rows.last))
              .nonNulls
              .toList()
            ..sort();
      // Keep the combined timeline in order across independently paginated feeds.
      if (!searching && dates.isNotEmpty) {
        rows.removeWhere(
          (row) => transactionDate(row)?.isBefore(dates.last) ?? false,
        );
      }
      rows.sort((a, b) {
        final aDate = transactionDate(a);
        final bDate = transactionDate(b);
        if (aDate == null) return bDate == null ? 0 : 1;
        return bDate?.compareTo(aDate) ?? -1;
      });
    }
    if (searching) {
      rows.removeWhere((item) {
        final searchable = [
          transactionTitle(item),
          _provider(item),
          item['service'],
          item['status'],
          item['reference'],
          item['phone'],
          if (item['amount'] case final int amount) formatNaira(amount),
        ].join(' ').toLowerCase();
        return !terms.every(searchable.contains);
      });
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const PageStorageKey('activity-scroll'),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: AppTheme.pagePadding,
        children: [
          const SectionHeading('Transactions', page: true),
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: 'Search transactions',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: searching
                  ? IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(_search.clear),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final filter in _filters.entries)
                ChoiceChip(
                  label: Text(filter.value),
                  selected: _filter == filter.key,
                  onSelected: _busy
                      ? null
                      : (selected) {
                          if (!selected) return;
                          setState(() {
                            _filter = filter.key;
                            _error = null;
                          });
                          _load();
                        },
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (rows.isNotEmpty)
            TransactionList(
              items: rows,
              onOpen: widget.onOpen,
              groupByDate: true,
            ),
          if (_busy && rows.isEmpty)
            const LoadingSkeleton(label: 'Loading transactions'),
          if (_busy && rows.isNotEmpty)
            const LinearProgressIndicator(
              semanticsLabel: 'Updating transactions',
            ),
          if (_error != null)
            MessageState(
              rows.isEmpty
                  ? _error!
                  : 'Could not update transactions. Showing saved results.',
              icon: Icons.cloud_off_outlined,
              action: 'Try again',
              onAction: _busy ? null : () => _load(append: _retryAppend),
            )
          else if (!_busy && rows.isEmpty)
            MessageState(
              searching
                  ? (canLoadMore
                        ? 'No matches in loaded transactions. Load more to keep searching.'
                        : 'No matching transactions.')
                  : 'No transactions in this view.',
              icon: Icons.receipt_long_outlined,
              action: searching ? null : 'Browse services',
              onAction: searching ? null : widget.onBrowse,
            ),
          if (!_busy && _error == null && canLoadMore)
            TextButton(
              onPressed: () => _load(append: true),
              child: const Text('Load more'),
            ),
        ],
      ),
    );
  }
}

class ReceiptView extends StatefulWidget {
  const ReceiptView({
    super.key,
    required this.item,
    required this.api,
    required this.token,
    this.onWalletUpdated,
  });

  final Transaction item;
  final TongoPayApi api;
  final String token;
  final Future<void> Function()? onWalletUpdated;

  @override
  State<ReceiptView> createState() => _ReceiptViewState();
}

class _ReceiptViewState extends State<ReceiptView> {
  late final Transaction _item = {...widget.item};
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.item['kind'] == 'purchase') _check();
  }

  Future<void> _check() async {
    final reference = _item['reference'];
    if (reference is! String || _busy) return;
    final funding = _item['kind'] == 'deposit';
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.send(
        funding ? 'POST' : 'GET',
        funding
            ? 'wallet/deposits/${Uri.encodeComponent(reference)}/verify'
            : 'purchases/${Uri.encodeComponent(reference)}',
        token: widget.token,
        body: funding ? const {} : null,
      );
      if (!mounted) return;
      if (!funding && result['found'] != true) {
        setState(() => _error = 'Additional details are not available yet.');
      } else {
        setState(() {
          if (funding) {
            if (result['status'] case final String status) {
              _item['status'] = status;
            }
          } else {
            _item.addAll(result);
          }
        });
        if (StatusLabel.confirmed(_item['status'] as String?)) {
          await widget.onWalletUpdated?.call();
        }
      }
    } on ApiFailure {
      if (mounted) {
        setState(
          () => _error = 'Could not update this transaction. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share(String receipt) async {
    try {
      await const MethodChannel('ng.tongopay/external')
          .invokeMethod<void>('shareReceipt', receipt);
    } on MissingPluginException {
      await _copy(receipt, 'Receipt copied');
    } on PlatformException {
      await _copy(receipt, 'Receipt copied');
    }
  }

  Future<void> _copy(String text, String confirmation) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(confirmation)));
  }

  Widget _detail(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: AppTheme.secondary),
        ),
        const SizedBox(height: 4),
        Text(value, style: Theme.of(context).textTheme.bodyMedium),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final status = _item['status'] as String?;
    final reference = _item['reference'] as String?;
    final amount = _item['amount'];
    final date = transactionDate(_item);
    final recipient = _maskedRecipient(_item);
    final electricityToken = _item['provider_token'] as String?;
    final provider = _provider(_item);
    final title = transactionTitle(_item);
    final confirmed = StatusLabel.confirmed(status);
    return AppScaffold(
      title: confirmed ? 'Receipt' : 'Transaction details',
      body: ListView(
        padding: AppTheme.pagePadding,
        children: [
          const Center(
            child: Image(
              image: AssetImage('assets/tongopay-mark.png'),
              width: 64,
              height: 40,
              semanticLabel: 'TongoPay',
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
              color: tongoInk,
              borderRadius: AppTheme.cardRadius,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  backgroundColor: tongoMint,
                  foregroundColor: tongoInk,
                  child: Icon(_serviceIcon(_item)),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(color: Colors.white),
                ),
                if (amount is int) ...[
                  const SizedBox(height: 6),
                  MoneyText(
                    amount,
                    style: Theme.of(context).textTheme.headlineLarge
                        ?.copyWith(color: Colors.white),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: AppTheme.pagePadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_item['kind'] != 'adjustment') ...[
                    StatusLabel(status),
                    const Divider(height: 24),
                  ],
                  if (date != null)
                    _detail(
                      context,
                      'Date and time',
                      '${MaterialLocalizations.of(context).formatMediumDate(date)} · ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
                    ),
                  if (provider.isNotEmpty)
                    _detail(context, 'Provider', provider),
                  if (recipient.isNotEmpty)
                    _detail(context, 'Recipient', recipient),
                  if (reference != null) ...[
                    const Divider(height: 24),
                    Text(
                      'Reference',
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: AppTheme.secondary),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      reference,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    TextButton.icon(
                      onPressed: () => _copy(reference, 'Reference copied'),
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      label: const Text('Copy reference'),
                    ),
                  ],
                  if (confirmed &&
                      _item['service'] == 'electricity' &&
                      electricityToken?.isNotEmpty == true) ...[
                    const SizedBox(height: 8),
                    const Text('Electricity token'),
                    SelectableText(electricityToken!),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_busy)
            const LinearProgressIndicator(
              semanticsLabel: 'Checking transaction',
            ),
          if (_error != null)
            MessageState(
              _error!,
              icon: Icons.info_outline,
              action: 'Try again',
              onAction: _busy ? null : _check,
            ),
          if (reference != null && status == 'pending')
            FilledButton.icon(
              onPressed: _busy ? null : _check,
              icon: const Icon(Icons.refresh),
              label: const Text('Check status'),
            ),
          if (confirmed && amount is int && reference != null)
            OutlinedButton.icon(
              onPressed: () => _share(
                'TongoPay receipt\n$title\nAmount: ${formatNaira(amount)}\nStatus: Successful\nReference: $reference',
              ),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share receipt'),
            ),
          TextButton(
            onPressed: () => openSupport(context, reference: reference),
            child: const Text('Contact support'),
          ),
        ],
      ),
    );
  }
}
