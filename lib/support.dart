import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_components.dart';
import 'app_theme.dart';

Future<void> openSupport(BuildContext context, {String? reference}) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => _SupportScreen(reference: reference)),
    );

Future<void> openExternalLink(BuildContext context, Uri uri) async {
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } on Exception {
    // The device may not have an application that can handle this link.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open the link on this device.')),
    );
  }
}

class _SupportScreen extends StatelessWidget {
  const _SupportScreen({this.reference});

  final String? reference;

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: 'Help & support',
    body: ListView(
      padding: AppTheme.pagePadding,
      children: [
        const SectionHeading('Payment questions'),
        const SizedBox(height: 12),
        const Card(
          child: Column(
            children: [
              ExpansionTile(
                title: Text('My payment is pending'),
                children: [
                  Padding(
                    padding: AppTheme.pagePadding,
                    child: Text(
                      'Open the transaction and check its status. If money was deducted, avoid paying again and contact support with your reference.',
                    ),
                  ),
                ],
              ),
              ExpansionTile(
                title: Text('Where is my reference?'),
                children: [
                  Padding(
                    padding: AppTheme.pagePadding,
                    child: Text(
                      'Open the payment in Transactions and select Copy reference.',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => openExternalLink(
            context,
            Uri(
              scheme: 'mailto',
              path: 'Tongopay.ng@gmail.com',
              query:
                  'subject=${Uri.encodeComponent('TongoPay support')}${reference == null ? '' : '&body=${Uri.encodeComponent('Transaction reference: $reference')}'}',
            ),
          ),
          icon: const Icon(Icons.mail_outline),
          label: const Text('Email support'),
        ),
        const SelectableText('Tongopay.ng@gmail.com'),
      ],
    ),
  );
}

Uri? whatsappSupportUri(Object? settings) {
  if (settings is! Map) return null;
  final number = settings['whatsapp_number'];
  if (number is! String || !RegExp(r'^[1-9][0-9]{9,14}$').hasMatch(number)) {
    return null;
  }
  return Uri.https('wa.me', '/$number', {
    'text': 'Hello TongoPay Support, I need assistance.',
  });
}

Uri? whatsappCommunityUri(Object? settings) {
  if (settings is! Map) return null;
  final link = settings['whatsapp_community_url'];
  if (link is! String ||
      !RegExp(r'^https://chat\.whatsapp\.com/[A-Za-z0-9_-]+$').hasMatch(link)) {
    return null;
  }
  return Uri.tryParse(link);
}
