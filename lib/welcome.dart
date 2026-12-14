import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import 'device_session.dart';
import 'app_components.dart';
import 'sign_in.dart';

class WelcomeGate extends StatefulWidget {
  const WelcomeGate({super.key});

  @override
  State<WelcomeGate> createState() => _WelcomeGateState();
}

class _WelcomeGateState extends State<WelcomeGate> {
  static const _storage = FlutterSecureStorage();
  static const _key = 'welcome_seen';
  bool? _seen;
  bool _createAccount = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    var seen = false;
    try {
      seen =
          await _storage.read(key: _key) == '1' ||
          (await DeviceSession.read())?.isNotEmpty == true;
    } on Exception {
      seen = true;
    }
    if (mounted) setState(() => _seen = seen);
  }

  Future<void> _continue(bool createAccount) async {
    setState(() {
      _seen = true;
      _createAccount = createAccount;
    });
    try {
      await _storage.write(key: _key, value: '1');
    } on Exception {
      // Sign-in remains available when local storage is unavailable.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_seen == null) {
      return const Scaffold(body: Center(child: TongoLoadingMark()));
    }
    if (_seen!) return SignInScreen(openRegistration: _createAccount);

    final typography = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: const Color(0xFFF5F9F8),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Image.asset(
                    'assets/tongopay-mark.png',
                    width: 84,
                    height: 60,
                    semanticLabel: 'TongoPay',
                  ),
                ),
                const SizedBox(height: 22),
                const _ServiceIllustration(),
                const SizedBox(height: 26),
                Text(
                  'Top up. Pay bills.\nCarry on.',
                  style: typography.headlineLarge?.copyWith(
                    color: const Color(0xFF092F38),
                    height: 1.08,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Buy airtime and data, pay utility bills, and manage your wallet in one place.',
                  style: typography.bodyLarge?.copyWith(
                    color: const Color(0xFF49655F),
                  ),
                ),
                const SizedBox(height: 28),
                FilledButton(
                  onPressed: () => _continue(true),
                  child: const Text('Create an account'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => _continue(false),
                  child: const Text('Sign in'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ServiceIllustration extends StatelessWidget {
  const _ServiceIllustration();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF092F38), Color(0xFF087F68)],
          ),
        ),
        padding: const EdgeInsets.symmetric(vertical: 26),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _tile(Icons.phone_iphone, -0.16, const Color(0xFFF4FFFA)),
                _tile(Icons.wifi_rounded, 0.13, const Color(0xFFB7F3DB)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _tile(Icons.bolt_rounded, -0.10, const Color(0xFFFFEAC1)),
                _tile(Icons.live_tv_rounded, 0.12, const Color(0xFFD4F0F5)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Widget _tile(IconData icon, double angle, Color color) {
    return Transform.rotate(
      angle: angle,
      child: Container(
        width: 82,
        height: 66,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [
            BoxShadow(
              color: Color(0x55001C22),
              offset: Offset(0, 8),
              blurRadius: 12,
            ),
          ],
        ),
        child: Icon(icon, size: 31, color: const Color(0xFF092F38)),
      ),
    );
  }
}
