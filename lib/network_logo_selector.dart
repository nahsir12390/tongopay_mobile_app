import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// Lets a customer choose a provider by tapping its recognizable brand mark.
class NetworkLogoSelector extends StatelessWidget {
  const NetworkLogoSelector({
    super.key,
    required this.networks,
    required this.selectedNetwork,
    required this.onSelected,
    this.enabled = true,
  });

  final List<String> networks;
  final String? selectedNetwork;
  final ValueChanged<String> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Choose a network', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 10.0;
            final count =
                MediaQuery.textScalerOf(context).scale(14) > 17 ||
                    constraints.maxWidth < 280
                ? 2
                : 4;
            final tileWidth =
                (constraints.maxWidth - gap * (count - 1)) / count;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final network in networks)
                  _NetworkTile(
                    network: network,
                    width: tileWidth,
                    selected: network == selectedNetwork,
                    enabled: enabled,
                    selectedColor: colors.primary,
                    onTap: () => onSelected(network),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _NetworkTile extends StatelessWidget {
  const _NetworkTile({
    required this.network,
    required this.width,
    required this.selected,
    required this.enabled,
    required this.selectedColor,
    required this.onTap,
  });

  final String network;
  final double width;
  final bool selected;
  final bool enabled;
  final Color selectedColor;
  final VoidCallback onTap;

  ({Color background, Color foreground, String mark, double fontSize})
  get _brand {
    final normalized = network.toLowerCase().replaceAll(' ', '');
    if (normalized.contains('mtn')) {
      return (
        background: const Color(0xFFFFCC00),
        foreground: const Color(0xFF171717),
        mark: 'MTN',
        fontSize: 18,
      );
    }
    if (normalized.contains('airtel')) {
      return (
        background: const Color(0xFFED1C24),
        foreground: Colors.white,
        mark: 'airtel',
        fontSize: 12,
      );
    }
    if (normalized.contains('glo')) {
      return (
        background: const Color(0xFF13A538),
        foreground: Colors.white,
        mark: 'glo',
        fontSize: 17,
      );
    }
    if (normalized.contains('9mobile') || normalized.contains('etisalat')) {
      return (
        background: const Color(0xFF142D20),
        foreground: const Color(0xFFB5D334),
        mark: '9',
        fontSize: 20,
      );
    }
    return (
      background: selectedColor,
      foreground: Colors.white,
      mark: network.trim().isEmpty ? '?' : network.trim()[0].toUpperCase(),
      fontSize: 18,
    );
  }

  @override
  Widget build(BuildContext context) {
    final brand = _brand;
    final borderColor = selected ? selectedColor : AppTheme.border;
    return Semantics(
      button: true,
      selected: selected,
      label: '$network network${selected ? ', selected' : ''}',
      child: SizedBox(
        width: width,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 3),
            decoration: BoxDecoration(
              color: selected ? selectedColor.withValues(alpha: 0.08) : null,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor, width: selected ? 2 : 1),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: brand.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      brand.mark,
                      maxLines: 1,
                      style: TextStyle(
                        color: brand.foreground,
                        fontWeight: FontWeight.w800,
                        fontSize: brand.fontSize,
                        letterSpacing: brand.mark == 'MTN' ? -1 : 0,
                        fontStyle: brand.mark == 'glo'
                            ? FontStyle.italic
                            : null,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  network,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: selected ? selectedColor : null,
                    fontWeight: selected ? FontWeight.w700 : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
