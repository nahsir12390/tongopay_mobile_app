import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'app_theme.dart';

class AppScaffold extends StatelessWidget {
  const AppScaffold({super.key, required this.title, required this.body});

  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: body,
        ),
      ),
    ),
  );
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.label, {super.key, this.page = false});

  final String label;
  final bool page;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      label,
      style: page
          ? Theme.of(context).textTheme.headlineSmall
          : Theme.of(context).textTheme.titleLarge,
    ),
  );
}

class MoneyText extends StatelessWidget {
  const MoneyText(this.amount, {super.key, this.style, this.credit = false});

  final int amount;
  final TextStyle? style;
  final bool credit;

  @override
  Widget build(BuildContext context) => Text(
    '${credit && amount > 0 ? '+' : ''}${formatNaira(amount)}',
    style: (style ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

class BalanceCard extends StatelessWidget {
  const BalanceCard({
    super.key,
    required this.amount,
    this.visible = true,
    this.onToggle,
    this.onAdd,
    this.onHistory,
    this.addLabel = 'Fund wallet',
  });

  final int? amount;
  final bool visible;
  final VoidCallback? onToggle;
  final VoidCallback? onAdd;
  final VoidCallback? onHistory;
  final String addLabel;

  @override
  Widget build(BuildContext context) {
    final balanceStyle = Theme.of(context).textTheme.headlineLarge
        ?.copyWith(color: Colors.white);
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: tongoInk,
        borderRadius: AppTheme.cardRadius,
      ),
      child: Padding(
        padding: AppTheme.pagePadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Available balance',
                    style: TextStyle(color: tongoMint),
                  ),
                ),
                if (onToggle != null)
                  IconButton(
                    tooltip: visible ? 'Hide balance' : 'Show balance',
                    color: Colors.white,
                    onPressed: onToggle,
                    icon: Icon(
                      visible
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
              ],
            ),
            if (!visible)
              Text(
                '••••••',
                semanticsLabel: 'Balance hidden',
                style: balanceStyle,
              )
            else if (amount case final int value)
              MoneyText(value, style: balanceStyle)
            else
              const Text(
                'Balance unavailable',
                style: TextStyle(color: Colors.white),
              ),
            if (onAdd != null || onHistory != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (onAdd != null)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: tongoMint,
                        foregroundColor: tongoInk,
                      ),
                      onPressed: onAdd,
                      icon: const Icon(Icons.add),
                      label: Text(addLabel),
                    ),
                  if (onHistory != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      onPressed: onHistory,
                      icon: const Icon(Icons.history),
                      label: const Text('History'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class StatusLabel extends StatelessWidget {
  const StatusLabel(this.status, {super.key});

  final String? status;

  static bool confirmed(String? status) =>
      status == 'completed' || status == 'success' || status == 'successful';

  @override
  Widget build(BuildContext context) {
    final (label, icon, color) = switch (status) {
      'completed' || 'success' || 'successful' => (
        'Successful',
        Icons.check_circle_outline,
        AppTheme.success,
      ),
      'pending' ||
      'processing' => ('Pending', Icons.schedule, AppTheme.pending),
      'failed' => ('Failed', Icons.error_outline, AppTheme.failure),
      'abandoned' => ('Abandoned', Icons.cancel_outlined, AppTheme.failure),
      'expired' => ('Expired', Icons.event_busy_outlined, AppTheme.failure),
      'refunded' || 'reversed' => ('Reversed', Icons.undo, AppTheme.secondary),
      _ => ('Status unavailable', Icons.help_outline, AppTheme.secondary),
    };
    return Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: ExcludeSemantics(child: Icon(icon, color: color, size: 16)),
          ),
          TextSpan(text: ' $label'),
        ],
      ),
      style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
    );
  }
}

class MessageState extends StatelessWidget {
  const MessageState(
    this.message, {
    super.key,
    required this.icon,
    this.action,
    this.onAction,
  });

  final String message;
  final IconData icon;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: AppTheme.pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: tongoGreen),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(liveRegion: true, child: Text(message)),
              ),
            ],
          ),
          if (action != null)
            TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    ),
  );
}

class LoadingSkeleton extends StatelessWidget {
  const LoadingSkeleton({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: label,
    child: ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: TongoLoadingMark()),
          const SizedBox(height: 12),
          for (final height in [48.0, 88.0, 64.0])
            Container(
              height: height,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: const BoxDecoration(
                color: AppTheme.border,
                borderRadius: AppTheme.cardRadius,
              ),
            ),
        ],
      ),
    ),
  );
}

class TongoLoadingMark extends StatefulWidget {
  const TongoLoadingMark({super.key});

  @override
  State<TongoLoadingMark> createState() => _TongoLoadingMarkState();
}

class _TongoLoadingMarkState extends State<TongoLoadingMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
      _pulse.value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: ScaleTransition(
      scale: Tween<double>(begin: 0.9, end: 1.0).animate(_pulse),
      child: Image.asset('assets/tongopay-mark.png', width: 64, height: 48),
    ),
  );
}

class SummaryLine extends StatelessWidget {
  const SummaryLine(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final valueText = Text(
      value,
      style: const TextStyle(
        fontWeight: FontWeight.w600,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 260 ||
              MediaQuery.textScalerOf(context).scale(14) > 19) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(label), const SizedBox(height: 2), valueText],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(label)),
              const SizedBox(width: 12),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: valueText,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
