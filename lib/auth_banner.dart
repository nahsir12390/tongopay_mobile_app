import 'package:material_ui/material_ui.dart';

import 'home.dart';

class AuthBanner extends StatelessWidget {
  const AuthBanner({
    super.key,
    required this.title,
    required this.description,
    this.compact = false,
  });

  final String title;
  final String description;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [tongoInk, Color(0xFF075347)],
                ),
              ),
            ),
          ),
          const Positioned(top: -67, right: -58, child: _BrandRings()),
          Padding(
            padding: EdgeInsets.fromLTRB(
              22,
              compact ? 14 : 22,
              22,
              compact ? 15 : 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style:
                      (compact
                              ? Theme.of(context).textTheme.headlineSmall
                              : Theme.of(context).textTheme.headlineMedium)
                          ?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.1,
                            height: 1.08,
                          ),
                ),
                SizedBox(height: compact ? 4 : 8),
                Text(
                  description,
                  style: TextStyle(
                    color: Color(0xFFCEF0E2),
                    fontSize: compact ? 13 : 14,
                    height: compact ? 1.25 : 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandRings extends StatelessWidget {
  const _BrandRings();

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 192,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final size in [192.0, 156.0, 120.0])
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0x336EE7B7)),
              ),
            ),
        ],
      ),
    );
  }
}
