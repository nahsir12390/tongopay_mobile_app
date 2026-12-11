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
