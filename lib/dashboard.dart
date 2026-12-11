import 'package:material_ui/material_ui.dart';

import 'app_components.dart';
import 'app_theme.dart';
import 'support.dart';
import 'transactions.dart';

class Dashboard extends StatelessWidget {
  const Dashboard({
    super.key,
    required this.onSelectTab,
    required this.username,
    required this.balance,
    required this.balanceVisible,
    required this.onToggleBalance,
    required this.onAddMoney,
    required this.recentActivity,
    this.onOpenTransaction,
    this.onRefresh,
    this.onBuyData,
    this.onBuyAirtime,
    this.onBuyElectricity,
    this.onBuyCable,
    this.error,
  });

  final ValueChanged<int> onSelectTab;
  final String username;
  final int? balance;
  final bool balanceVisible;
  final VoidCallback onToggleBalance;
  final VoidCallback onAddMoney;
  final List<Transaction> recentActivity;
  final ValueChanged<Transaction>? onOpenTransaction;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onBuyData;
  final VoidCallback? onBuyAirtime;
  final VoidCallback? onBuyElectricity;
  final VoidCallback? onBuyCable;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final preview = onRefresh == null;
    final services = [
      (label: 'Buy data', icon: Icons.wifi, onTap: onBuyData),
      (label: 'Airtime', icon: Icons.phone_android, onTap: onBuyAirtime),
      (
        label: 'Electricity',
        icon: Icons.bolt_outlined,
        onTap: onBuyElectricity,
      ),
      (label: 'Cable TV', icon: Icons.tv_outlined, onTap: onBuyCable),
    ];
    final content = ListView(
      key: const PageStorageKey('home-scroll'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: AppTheme.pagePadding,
      children: [
        Row(
          children: [
            const CircleAvatar(
              backgroundColor: tongoMint,
              foregroundColor: tongoInk,
              child: Icon(Icons.person_outline),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeading(
                    preview ? 'Dashboard preview' : 'Welcome back',
                    page: true,
                  ),
                  if (!preview)
                    Text(
                      '@$username',
                      style: const TextStyle(color: AppTheme.secondary),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        BalanceCard(
          amount: balance,
          visible: balanceVisible,
          onToggle: onToggleBalance,
          onAdd: onAddMoney,
          addLabel: preview ? 'Fund wallet' : 'Add money',
          onHistory: () => onSelectTab(1),
        ),
        if (error != null) ...[
          const SizedBox(height: 8),
          MessageState(
            'Could not refresh your account. Showing the last available information.',
            icon: Icons.cloud_off_outlined,
            action: 'Try again',
            onAction: onRefresh,
          ),
        ],
        const SizedBox(height: 24),
        const SectionHeading('Quick services'),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            final columns =
                constraints.maxWidth >= 350 &&
                    MediaQuery.textScalerOf(context).scale(14) <= 17
                ? 4
                : 2;
            final tileWidth =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final service in services)
                  SizedBox(
                    width: tileWidth,
                    child: ServiceTile(
                      label: service.label,
                      icon: service.icon,
                      onTap: service.onTap,
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            const Expanded(child: SectionHeading('Recent activity')),
            TextButton(
              onPressed: () => onSelectTab(1),
              child: const Text('View all'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (recentActivity.isEmpty)
          const MessageState(
            'No recent transactions to show.',
            icon: Icons.receipt_long_outlined,
          )
        else if (onOpenTransaction case final open?)
          TransactionList(items: recentActivity.take(5).toList(), onOpen: open),
        if (!preview)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => openSupport(context),
              icon: const Icon(Icons.help_outline),
              label: const Text('Help & support'),
            ),
          ),
      ],
    );
    final refresh = onRefresh;
    return refresh == null
        ? content
        : RefreshIndicator(onRefresh: refresh, child: content);
  }
}

class ServiceTile extends StatelessWidget {
  const ServiceTile({
    super.key,
    required this.label,
    required this.icon,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Column(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: AppTheme.tint,
              foregroundColor: tongoInk,
              child: Icon(icon, size: 20),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ],
        ),
      ),
    ),
  );
}
