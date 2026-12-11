import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_contacts/flutter_contacts.dart';

import 'api.dart';
import 'app_components.dart';
import 'app_theme.dart';
import 'purchase_ui.dart';
import 'transaction_result_screen.dart';
import 'pending_bill_purchase.dart';
import 'pin_keypad_field.dart';
import 'network_detection.dart';
import 'network_logo_selector.dart';

class BuyDataScreen extends StatefulWidget {
  const BuyDataScreen({
    super.key,
    required this.api,
    required this.token,
    required this.user,
    required this.balance,
    required this.hasTransactionPin,
    required this.onOpenTransactionPin,
    required this.onPurchased,
    this.onAddMoney,
  });

  final TongoPayApi api;
  final String token;
  final Map<String, dynamic> user;
  final int? balance;
  final bool hasTransactionPin;
  final Future<bool> Function() onOpenTransactionPin;
  final Future<void> Function() onPurchased;
  final VoidCallback? onAddMoney;

  @override
  State<BuyDataScreen> createState() => _BuyDataScreenState();
}

class _BuyDataScreenState extends State<BuyDataScreen> {
  final _form = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _pin = TextEditingController();
  List<String> _networks = [];
  List<Map<String, dynamic>> _plans = [];
  String? _network;
  String? _planId;
  String? _error;
  String? _reference;
  String? _notice;
  final _scroll = ScrollController();
  bool _loadingNetworks = true;
  bool _loadingPlans = false;
  bool _networkWasDetected = false;
  bool _buying = false;
  bool? _selfRecipient;
  late bool _hasTransactionPin = widget.hasTransactionPin;
  int _step = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _restorePending());
    _loadNetworks();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _phone.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _loadNetworks({bool forceRefresh = false}) async {
    setState(() {
      _loadingNetworks = true;
      _error = null;
    });
    try {
      final data = await widget.api.send(
        'GET',
        'catalog',
        token: widget.token,
        bypassCache: forceRefresh,
      );
      final networks = data['data_networks'];
      if (networks is! List) {
        throw const ApiFailure('Could not load data networks.');
      }
      if (!mounted) return;
      final availableNetworks = networks.whereType<String>().toList();
      setState(() {
        _networks = availableNetworks;
        if (_network != null && !availableNetworks.contains(_network)) {
          _network = null;
          _plans = [];
          _planId = null;
        }
        _loadingNetworks = false;
        _notice = data['data_available'] == false
            ? 'Data purchases are temporarily unavailable.'
            : availableNetworks.isEmpty
            ? 'No data networks are currently available.'
            : null;
      });
      _detectNetworkFromPhone(_phone.text);
    } on ApiFailure catch (failure) {
      if (mounted) {
        setState(() {
          _error = failure.message;
          _loadingNetworks = false;
        });
      }
    }
  }

  Future<void> _selectNetwork(
    String network, {
    bool forceRefresh = false,
    bool automatic = false,
    bool loadPlans = true,
  }) async {
    if (_buying) return;
    final sameNetwork = network == _network;
    if (sameNetwork && (_plans.isNotEmpty || _loadingPlans)) return;
    if (!sameNetwork) {
      setState(() {
        _network = network;
        _networkWasDetected = automatic;
        _plans = [];
        _planId = null;
        _loadingPlans = false;
        _error = null;
        _notice = null;
        _reference = null;
      });
    }
    if (!loadPlans) return;
    setState(() {
      _loadingPlans = true;
      _error = null;
      _notice = null;
    });
    try {
      final result = await widget.api.send(
        'GET',
        'services/data/plans?network=${Uri.encodeQueryComponent(network)}',
        token: widget.token,
        bypassCache: forceRefresh,
      );
      final plans = result['plans'];
      if (plans is! List) {
        throw const ApiFailure('Could not load data bundles.');
      }
      if (!mounted || _network != network) return;
      final available = plans.whereType<Map<String, dynamic>>().toList();
      setState(() {
        _plans = available;
        _planId = null;
        _loadingPlans = false;
        _notice = available.isEmpty
            ? 'No data bundles are currently available for $network.'
            : null;
      });
    } on ApiFailure catch (failure) {
      if (mounted && _network == network) {
        setState(() {
          _error = failure.message;
          _loadingPlans = false;
        });
      }
    }
  }

  void _detectNetworkFromPhone(String value) {
    final key = detectNigerianMobileNetwork(value);
    if (key == null) {
      if (_networkWasDetected && mounted) {
        setState(() {
          _network = null;
          _plans = [];
          _planId = null;
          _networkWasDetected = false;
          _loadingPlans = false;
          _notice = null;
        });
      }
      return;
    }
    final match = _networks
        .where((item) => canonicalNetworkName(item) == key)
        .firstOrNull;
    if (match != null && match != _network) {
      _selectNetwork(match, automatic: true, loadPlans: false);
    } else if (match != null) {
      _networkWasDetected = true;
    }
  }

  Future<void> _chooseContact() async {
    setState(() {
      _selfRecipient = false;
      _reference = null;
    });
    final permission = await FlutterContacts.permissions.request(
      PermissionType.read,
    );
    if (permission != PermissionStatus.granted &&
        permission != PermissionStatus.limited) {
      if (mounted) {
        setState(
          () => _error = permission == PermissionStatus.permanentlyDenied
              ? 'Allow contacts access in your device settings to choose a recipient.'
              : 'Contacts access is needed to select another recipient.',
        );
      }
      return;
    }
    try {
      final contacts = await FlutterContacts.getAll(
        properties: {ContactProperty.phone},
        limit: 500,
      );
      if (!mounted) return;
      final selected = await showModalBottomSheet<Contact>(
        context: context,
        isScrollControlled: true,
        builder: (context) => _ContactPickerSheet(contacts: contacts),
      );
      final phone = selected?.phones.firstOrNull?.number;
      if (phone != null && mounted) {
        setState(() {
          _selfRecipient = false;
          _phone.text = _normalizePhone(phone);
          _reference = null;
          _error = null;
        });
        _detectNetworkFromPhone(_phone.text);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not open contacts. Enter the recipient number manually.',
        );
      }
    }
  }

  String _normalizePhone(String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    return digits.startsWith('234') && digits.length == 13
        ? '0${digits.substring(3)}'
        : digits;
  }

  void _goToBundles() {
    if (!_form.currentState!.validate() || _network == null || _loadingPlans) {
      return;
    }
    if (_plans.isEmpty) {
      setState(() {
        _step = 1;
        _error = null;
      });
      _selectNetwork(_network!);
      return;
    }
    setState(() {
      _step = 1;
      _error = null;
    });
  }

  Future<void> _setTransactionPin() async {
    final saved = await widget.onOpenTransactionPin();
    if (saved && mounted) {
      setState(() {
        _hasTransactionPin = true;
        _error = null;
      });
    }
  }

  int? get _owner => widget.user['id'] as int?;

  Future<void> _restorePending() async {
    final owner = _owner;
    if (owner == null) return;
    try {
      final reference = await PendingBillPurchase.read(owner, 'data');
      if (!mounted || reference == null || _buying) return;
      _showResult({
        'kind': 'purchase',
        'service': 'data',
        'reference': reference,
        'status': 'pending',
      });
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not read saved transaction status.');
      }
    }
  }

  void _showResult(Map<String, dynamic> item) {
    final owner = _owner;
    _pin.clear();

    showTransactionResult(
      context,
      item: item,
      api: widget.api,
      token: widget.token,
      refresh: widget.onPurchased,
      onResolved: () async {
        if (owner != null) await PendingBillPurchase.clear(owner, 'data');
      },
      freshForm: widget,
    );
  }

  Future<void> _purchase() async {
    if (_buying) return;
    if (!_hasTransactionPin) {
      await _setTransactionPin();
      return;
    }
    if (!_form.currentState!.validate()) return;
    final plan = _plans.where((item) => item['id'] == _planId).firstOrNull;
    if (plan == null) return;
    final price = plan['price'];
    if (price is! int) {
      setState(
        () => _error = 'The bundle price is unavailable. Please reload.',
      );
      return;
    }
    final confirmed = await confirmPurchase(
      context,
      title: 'Review data purchase',
      service: plan['name']?.toString() ?? 'Data bundle',
      recipient: _phone.text.trim(),
      total: price,
      action: 'Buy data',
    );
    if (confirmed != true || !mounted || _buying) return;
    setState(() {
      _buying = true;
      _error = null;
      _notice = null;
      _reference ??= _newReference();
    });
    try {
      final owner = _owner;
      if (owner != null) {
        final unresolved = await PendingBillPurchase.read(owner, 'data');
        if (!mounted) return;
        if (unresolved != null) {
          _showResult({
            'kind': 'purchase',
            'service': 'data',
            'reference': unresolved,
            'status': 'pending',
          });
          return;
        }
        await PendingBillPurchase.save(owner, 'data', _reference!);
      }
      final result = await widget.api.send(
        'POST',
        'purchases/data',
        token: widget.token,
        body: {
          'reference': _reference!,
          'plan_id': _planId!,
          'quoted_price': '$price',
          'phone': _phone.text.trim(),
          'pin': _pin.text,
        },
      );
      if (!mounted) return;
      final resultItem = <String, dynamic>{
        'reference': _reference,
        ...result,
        'kind': 'purchase',
        'service': 'data',
      };
      if (owner != null &&
          ['successful', 'failed'].contains(result['status'])) {
        await PendingBillPurchase.clear(owner, 'data');
      }
      if (!mounted) return;
      _reference = null;
      _pin.clear();
      _showResult(resultItem);
    } on ApiFailure catch (failure) {
      if (mounted && failure.status == null && _reference != null) {
        _showResult({
          'kind': 'purchase',
          'service': 'data',
          'reference': _reference,
          'status': 'pending',
        });
        return;
      }
      final owner = _owner;
      if (owner != null) await PendingBillPurchase.clear(owner, 'data');
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }

  String _newReference() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: 'Buy data',
    body: _loadingNetworks
        ? const Padding(
            padding: AppTheme.pagePadding,
            child: LoadingSkeleton(label: 'Loading mobile networks'),
          )
        : RefreshIndicator(
            onRefresh: () => _loadNetworks(forceRefresh: true),
            child: ListView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: AppTheme.pagePadding,
              children: [
                if (_error != null)
                  _MessageCard(message: _error!, warning: true),
                if (_error?.toLowerCase().contains(
                          'insufficient wallet balance',
                        ) ==
                        true &&
                    widget.onAddMoney != null)
                  OutlinedButton.icon(
                    onPressed: widget.onAddMoney,
                    icon: const Icon(Icons.add),
                    label: const Text('Add money'),
                  ),
                if (_notice != null)
                  _MessageCard(message: _notice!, warning: false),
                Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PurchaseBalance(widget.balance),
                      const SizedBox(height: 18),
                      PurchaseSteps(
                        stage: _step == 0
                            ? 0
                            : _planId == null
                            ? 1
                            : 2,
                        stages: const ['Recipient', 'Bundle', 'Confirm'],
                      ),
                      const SizedBox(height: 22),
                      Text(
                        '1. Recipient',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _RecipientChoice(
                              label: 'Self',
                              selected: _selfRecipient == true,
                              onTap: () {
                                setState(() {
                                  _selfRecipient = true;
                                  _phone.text = _normalizePhone(
                                    widget.user['phone'] as String? ?? '',
                                  );
                                  _reference = null;
                                });
                                _detectNetworkFromPhone(_phone.text);
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _RecipientChoice(
                              label: 'Others',
                              selected: _selfRecipient == false,
                              icon: Icons.contacts_outlined,
                              onTap: _chooseContact,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _phone,
                        enabled: !_buying && _selfRecipient == false,
                        keyboardType: TextInputType.phone,
                        maxLength: 11,
                        decoration: InputDecoration(
                          labelText: 'Phone number',
                          hintText: '08012345678',
                          counterText: '',
                          suffixIcon: _selfRecipient == false
                              ? IconButton(
                                  onPressed: _chooseContact,
                                  icon: const Icon(Icons.contacts_outlined),
                                  tooltip: 'Choose from contacts',
                                )
                              : null,
                        ),
                        validator: (value) => _selfRecipient == null
                            ? 'Choose Self or Others first.'
                            : RegExp(r'^0[789][01][0-9]{8}$')
                                  .hasMatch(value?.trim() ?? '')
                            ? null
                            : 'Enter a valid Nigerian phone number.',
                        onChanged: (value) {
                          _reference = null;
                          _detectNetworkFromPhone(value);
                        },
                      ),
                      const SizedBox(height: 16),
                      NetworkLogoSelector(
                        networks: _networks,
                        selectedNetwork: _network,
                        enabled: !_buying && _selfRecipient != null,
                        onSelected: (network) =>
                            _selectNetwork(network, loadPlans: false),
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed:
                            _buying || _loadingPlans || _selfRecipient == null
                            ? null
                            : _goToBundles,
                        icon: const Icon(Icons.arrow_forward),
                        label: const Text('Choose a bundle'),
                      ),
                      if (_step == 1 && _network != null) ...[
                        const Divider(height: 32),
                        const SizedBox(height: 16),
                        TextButton.icon(
                          onPressed: () => setState(() => _step = 0),
                          icon: const Icon(Icons.arrow_back),
                          label: const Text('Change recipient or network'),
                        ),
                        Text(
                          '2. Choose a bundle',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        if (_loadingPlans)
                          const Center(child: CircularProgressIndicator())
                        else if (_plans.isNotEmpty)
                          _DataPlanGrid(
                            plans: _plans,
                            selectedPlanId: _planId,
                            onSelected: (plan) => setState(() {
                              _planId = plan['id'] as String?;
                              _reference = null;
                            }),
                          ),
                        if (_plans.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            '3. Confirm purchase',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 10),
                          PinKeypadField(
                            controller: _pin,
                            enabled: !_buying && _hasTransactionPin,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'Enter transaction PIN to buy',
                              counterText: '',
                            ),
                            validator: (value) =>
                                RegExp(r'^[0-9]{4}$').hasMatch(value ?? '')
                                ? null
                                : 'Enter your 4-digit transaction PIN.',
                          ),
                          if (!_hasTransactionPin)
                            FilledButton.icon(
                              onPressed: _setTransactionPin,
                              icon: const Icon(Icons.lock_outline),
                              label: const Text('Set transaction PIN'),
                            ),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed:
                                _buying ||
                                    !_hasTransactionPin ||
                                    _planId == null
                                ? null
                                : _purchase,
                            icon: _buying
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.lock_outline),
                            label: Text(_buying ? 'Processing...' : 'Buy data'),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
  );
}

class _RecipientChoice extends StatelessWidget {
  const _RecipientChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon = Icons.person_outline,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onTap,
    icon: Icon(icon),
    label: Text(label),
    style: OutlinedButton.styleFrom(
      foregroundColor: selected
          ? const Color(0xFF05705F)
          : const Color(0xFF344054),
      backgroundColor: selected ? const Color(0xFFE9FAF3) : Colors.white,
      side: BorderSide(
        color: selected ? const Color(0xFF05705F) : const Color(0xFFD8E6E1),
      ),
      minimumSize: const Size(0, 48),
    ),
  );
}

class _DataPlanGrid extends StatelessWidget {
  const _DataPlanGrid({
    required this.plans,
    required this.selectedPlanId,
    required this.onSelected,
  });
  final List<Map<String, dynamic>> plans;
  final String? selectedPlanId;
  final ValueChanged<Map<String, dynamic>> onSelected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final largeText = MediaQuery.textScalerOf(context).scale(14) > 17;
      final count = largeText ? 1 : 2;
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: plans.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: count,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          // Extra vertical room prevents the price row overflowing on narrow
          // phones, where the two-column cards are short.
          mainAxisExtent: 48 + 90 * scale,
        ),
        itemBuilder: (context, index) {
          final plan = plans[index];
          final id = plan['id'] as String?;
          final selected = id == selectedPlanId;
          final price = plan['price'];
          final size = '${plan['size'] ?? plan['name'] ?? 'Data bundle'}';
          final type = '${plan['plan_type'] ?? 'Data'}';
          final validity = '${plan['validity'] ?? ''}';
          return InkWell(
            onTap: () => onSelected(plan),
            borderRadius: BorderRadius.circular(16),
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: selected ? const Color(0xFFE8FAF2) : Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: selected
                    ? const [
                        BoxShadow(
                          color: Color(0x1805705F),
                          blurRadius: 12,
                          offset: Offset(0, 4),
                        ),
                      ]
                    : null,
                border: Border.all(
                  color: selected
                      ? const Color(0xFF079477)
                      : const Color(0xFFE1EAE7),
                  width: selected ? 1.8 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEAF3F0),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            type,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF526B64),
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        selected
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color: selected
                            ? const Color(0xFF07866E)
                            : const Color(0xFFCCD9D5),
                        size: 19,
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    size,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF103743),
                      fontSize: 17,
                      height: 1.1,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (validity.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(
                          Icons.schedule_rounded,
                          size: 13,
                          color: Color(0xFF73847F),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            validity,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF73847F),
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const Spacer(),
                  if (price is int)
                    Text(
                      formatNaira(price),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                      style: const TextStyle(
                        color: Color(0xFF05705F),
                        fontSize: 15,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _ContactPickerSheet extends StatefulWidget {
  const _ContactPickerSheet({required this.contacts});
  final List<Contact> contacts;

  @override
  State<_ContactPickerSheet> createState() => _ContactPickerSheetState();
}

class _ContactPickerSheetState extends State<_ContactPickerSheet> {
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        18,
        18,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: [
            Text(
              'Choose a contact',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search contacts',
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Builder(
                builder: (context) {
                  final filtered = widget.contacts
                      .where(
                        (contact) =>
                            contact.phones.isNotEmpty &&
                            (contact.displayName ?? '').toLowerCase().contains(
                              _search.text.toLowerCase(),
                            ),
                      )
                      .toList();
                  if (filtered.isEmpty) {
                    return const Center(
                      child: Text('No contacts with phone numbers found.'),
                    );
                  }
                  return ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final contact = filtered[index];
                      return ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.person_outline),
                        ),
                        title: Text(
                          contact.displayName?.isNotEmpty == true
                              ? contact.displayName!
                              : 'Unknown contact',
                        ),
                        subtitle: Text(contact.phones.first.number),
                        onTap: () => Navigator.of(context).pop(contact),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message, required this.warning});

  final String message;
  final bool warning;

  @override
  Widget build(BuildContext context) => MessageState(
    message,
    icon: warning ? Icons.error_outline : Icons.info_outline,
  );
}
