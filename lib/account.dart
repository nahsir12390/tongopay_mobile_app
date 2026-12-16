import 'package:material_ui/material_ui.dart';

import 'app_components.dart';
import 'app_theme.dart';
import 'support.dart';

class AccountPage extends StatelessWidget {
  const AccountPage({
    super.key,
    required this.user,
    required this.domain,
    required this.hasTransactionPin,
    required this.hasAppPasscode,
    required this.onOpenPage,
    required this.onSignOut,
    this.whatsappCommunity,
  });

  final Map<String, dynamic> user;
  final String domain;
  final bool hasTransactionPin;
  final bool hasAppPasscode;
  final ValueChanged<String> onOpenPage;
  final VoidCallback onSignOut;
  final Uri? whatsappCommunity;

  @override
  Widget build(BuildContext context) {
    final name = user['name'] as String? ?? 'TongoPay customer';
    final username = user['username'] as String?;
    final tier = user['account_tier'] as String?;

    return ListView(
      key: const PageStorageKey('account-scroll'),
      padding: AppTheme.pagePadding,
      children: [
        const SectionHeading('Your account', page: true),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              colors: [Color(0xFF092F38), Color(0xFF087F68)],
            ),
          ),
          child: Padding(
            padding: AppTheme.pagePadding,
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 24,
                  backgroundColor: tongoMint,
                  foregroundColor: tongoInk,
                  child: Icon(Icons.person_outline),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (username?.isNotEmpty == true)
                        Text(
                          '@$username',
                          style: const TextStyle(color: Color(0xFFD0F5E7)),
                        ),
                      if (tier?.isNotEmpty == true)
                        Text(
                          '${tier![0].toUpperCase()}${tier.substring(1)}',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: const Color(0xFFB9F8DF)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        const SectionHeading('Account & security'),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              _AccountLink(
                icon: Icons.badge_outlined,
                title: 'Personal information',
                onTap: () => onOpenPage('profile'),
              ),
              const Divider(indent: 56),
              _AccountLink(
                icon: Icons.lock_outline,
                title: 'Transaction PIN',
                subtitle: hasTransactionPin ? 'Change PIN' : 'Set up PIN',
                onTap: () => onOpenPage('transaction-pin'),
              ),
              const Divider(indent: 56),
              _AccountLink(
                icon: Icons.password_outlined,
                title: 'Quick-access passcode',
                subtitle: hasAppPasscode
                    ? 'Change passcode'
                    : 'Set up passcode',
                onTap: () => onOpenPage('app-passcode'),
              ),
              const Divider(indent: 56),
              _AccountLink(
                icon: Icons.fingerprint,
                title: 'Biometrics',
                subtitle: 'Manage unlock and payment preferences',
                onTap: () => onOpenPage('biometrics'),
              ),
            ],
          ),
        ),
        if (domain == 'test') ...[
          const SizedBox(height: 8),
          const MessageState(
            'Test environment. This wallet is separate from live funds.',
            icon: Icons.science_outlined,
          ),
        ],
        const SizedBox(height: 24),
        const SectionHeading('Support & legal'),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              _AccountLink(
                icon: Icons.help_outline,
                title: 'Help & support',
                onTap: () => openSupport(context),
              ),
              const Divider(indent: 56),
              if (whatsappCommunity != null) ...[
                _AccountLink(
                  icon: Icons.groups_outlined,
                  title: 'Join WhatsApp community',
                  subtitle: 'Updates, announcements and offers',
                  onTap: () => openExternalLink(context, whatsappCommunity!),
                ),
                const Divider(indent: 56),
              ],
              _AccountLink(
                icon: Icons.description_outlined,
                title: 'Terms and conditions',
                onTap: () => openExternalLink(
                  context,
                  Uri.https('tongopay.ng', '/terms-and-conditions'),
                ),
              ),
              const Divider(indent: 56),
              _AccountLink(
                icon: Icons.privacy_tip_outlined,
                title: 'Privacy policy',
                onTap: () => openExternalLink(
                  context,
                  Uri.https('tongopay.ng', '/privacy-policy'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: onSignOut,
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
          style: OutlinedButton.styleFrom(foregroundColor: AppTheme.failure),
        ),
      ],
    );
  }
}

class _AccountLink extends StatelessWidget {
  const _AccountLink({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    minTileHeight: 48,
    leading: CircleAvatar(
      radius: 17,
      backgroundColor: AppTheme.tint,
      foregroundColor: tongoGreen,
      child: Icon(icon, size: 18),
    ),
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}
