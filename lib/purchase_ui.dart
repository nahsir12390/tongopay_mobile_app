import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'app_components.dart';
import 'app_theme.dart';
import 'transactions.dart';

Future<bool?> confirmPurchase(
  BuildContext context, {
  required String title,
  required String service,
  required String recipient,
  required int total,
  int? faceValue,
  String? customer,
  required String action,
}) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    scrollable: true,
    title: Text(title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SummaryLine('Service', service),
        SummaryLine('Recipient', recipient),
        if (customer != null) SummaryLine('Verified customer', customer),
        if (faceValue != null) SummaryLine('Amount', formatNaira(faceValue)),
        if (faceValue != null && total > faceValue)
          SummaryLine('Fee', formatNaira(total - faceValue)),
        if (faceValue != null && total < faceValue)
          SummaryLine('Discount', formatNaira(faceValue - total)),
        const Divider(),
        SummaryLine('Total charge', formatNaira(total)),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Back'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, true),
        child: Text(action),
      ),
    ],
  ),
);

void revealPurchaseResult(BuildContext context, ScrollController scroll) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted ||
        ModalRoute.of(context)?.isCurrent != true ||
        !scroll.hasClients) {
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(0);
    } else {
      scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  });
}

class PurchaseResultCard extends StatelessWidget {
  const PurchaseResultCard({
    super.key,
    required this.item,
    required this.api,
    required this.token,
    required this.onWalletUpdated,
  });

  final Transaction item;
  final TongoPayApi api;
  final String token;
  final Future<void> Function() onWalletUpdated;

  @override
  Widget build(BuildContext context) {
    final status = item['status'] as String?;
    return Card(
      child: Padding(
        padding: AppTheme.pagePadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeading('Purchase result'),
            const SizedBox(height: 8),
            StatusLabel(status),
            if (item['amount'] case final int amount) MoneyText(amount),
            TextButton.icon(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => ReceiptView(
                    item: item,
                    api: api,
                    token: token,
                    onWalletUpdated: onWalletUpdated,
                  ),
                ),
              ),
              icon: const Icon(Icons.receipt_long_outlined),
              label: Text(
                StatusLabel.confirmed(status)
                    ? 'View receipt'
                    : 'View status and reference',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PurchaseSteps extends StatelessWidget {
  const PurchaseSteps({super.key, required this.stage, required this.stages});

  final int stage;
  final List<String> stages;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 8,
    children: [
      for (var index = 0; index < stages.length; index++)
        Semantics(
          selected: index == stage,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${index + 1}. ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: stages[index]),
              ],
            ),
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: index == stage ? tongoGreen : AppTheme.secondary,
            ),
          ),
        ),
    ],
  );
}

class PurchaseBalance extends StatelessWidget {
  const PurchaseBalance(this.balance, {super.key});

  final int? balance;

  @override
  Widget build(BuildContext context) => Card(
    color: AppTheme.tint,
    child: Padding(
      padding: AppTheme.pagePadding,
      child: balance == null
          ? const Text('Wallet balance unavailable')
          : SummaryLine('Wallet balance', formatNaira(balance!)),
    ),
  );
}

class RecentRecipients extends StatefulWidget {
  const RecentRecipients({
    super.key,
    required this.api,
    required this.token,
    required this.service,
    required this.enabled,
    required this.onSelected,
  });

  final TongoPayApi api;
  final String token;
  final String service;
  final bool enabled;
  final ValueChanged<String> onSelected;

  @override
  State<RecentRecipients> createState() => _RecentRecipientsState();
}

class _RecentRecipientsState extends State<RecentRecipients> {
  late final Future<List<String>> _numbers = _load();

  Future<List<String>> _load() async {
    final numbers = <String>{};
    String? cursor;
    try {
      for (var page = 0; page < 3 && numbers.length < 8; page++) {
        final query = Uri(
          queryParameters: {'kind': 'purchase', 'cursor': ?cursor},
        ).query;
        final response = await widget.api.send(
          'GET',
          'transactions?$query',
          token: widget.token,
        );
        final rows = response['data'];
        if (rows is! List) break;
        for (final row in rows.whereType<Map<String, dynamic>>()) {
          final phone = row['phone'];
          if (row['service'] == widget.service &&
              row['status'] == 'successful' &&
              phone is String &&
              RegExp(r'^0[789][01][0-9]{8}$').hasMatch(phone)) {
            numbers.add(phone);
          }
        }
        final next = response['next_cursor'];
        if (next is! String || next.isEmpty || next == cursor) break;
        cursor = next;
      }
    } on ApiFailure {
      // Manual entry remains available when history cannot be loaded.
    }
    return numbers.take(8).toList();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<String>>(
    future: _numbers,
    builder: (context, snapshot) {
      final numbers = snapshot.data ?? const [];
      if (numbers.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Recent recipients',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final phone in numbers)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        label: Text(phone),
                        onPressed: widget.enabled
                            ? () => widget.onSelected(phone)
                            : null,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}
