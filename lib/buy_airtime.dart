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

class BuyAirtimeScreen extends StatefulWidget {
  const BuyAirtimeScreen({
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
  State<BuyAirtimeScreen> createState() => _BuyAirtimeScreenState();
}

class _BuyAirtimeScreenState extends State<BuyAirtimeScreen> {
  final _form = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _amount = TextEditingController();
  final _pin = TextEditingController();
  List<Map<String, dynamic>> _rates = [];
  Map<String, dynamic>? _rate;
  bool _loading = true;
  bool _buying = false;
  bool _available = true;
  String? _error;
  String? _notice;
  final _scroll = ScrollController();
  String? _reference;
  bool? _selfRecipient;
  bool _hasTransactionPin = false;
  bool _rateWasDetected = false;
  int _step = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _restorePending());
    _hasTransactionPin = widget.hasTransactionPin;
    _loadCatalog();
  }

  String _normalizePhone(String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    return digits.startsWith('234') && digits.length == 13
        ? '0${digits.substring(3)}'
        : digits;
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
              ? 'Allow contacts access in your device settings, or enter the number manually.'
              : 'Contacts access is needed to select another recipient. You can enter the number manually.',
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
        builder: (context) => _AirtimeContactPicker(contacts: contacts),
      );
      final phone = selected?.phones.firstOrNull?.number;
      if (phone != null && mounted) {
        setState(() {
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

  void _continueToAmount() {
    if (!_form.currentState!.validate() || _rate == null) return;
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

  @override
  void dispose() {
    _scroll.dispose();
    _phone.dispose();
    _amount.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final catalog = await widget.api.send(
        'GET',
        'catalog',
        token: widget.token,
        bypassCache: forceRefresh,
      );
      final rows = catalog['airtime_rates'];
      if (rows is! List) {
        throw const ApiFailure('Could not load airtime networks.');
      }
      if (!mounted) return;
      final rates = rows.whereType<Map<String, dynamic>>().toList();
      setState(() {
        _rates = rates;
        _available = catalog['airtime_available'] != false;
        if (_rate != null && !rates.any((rate) => rate['id'] == _rate!['id'])) {
          _rate = null;
        }
        _loading = false;
        if (!_available) {
          _notice = 'Airtime purchases are temporarily unavailable.';
        } else if (rates.isEmpty) {
          _notice = 'No airtime networks are currently available.';
        }
      });
      _detectNetworkFromPhone(_phone.text);
    } on ApiFailure catch (failure) {
      if (mounted) {
        setState(() {
          _error = failure.message;
          _loading = false;
        });
      }
    }
  }

  void _detectNetworkFromPhone(String value) {
    final key = detectNigerianMobileNetwork(value);
    if (key == null) {
      if (_rateWasDetected && mounted) {
        setState(() {
          _rate = null;
          _rateWasDetected = false;
        });
      }
      return;
    }
    final match = _rates.where((rate) {
      final network = rate['network'];
      return network is String && canonicalNetworkName(network) == key;
    }).firstOrNull;
    if (match != null && match['id'] != _rate?['id']) {
      setState(() {
        _rate = match;
        _rateWasDetected = true;
        _reference = null;
        _error = null;
        _notice = null;
      });
    } else if (match != null) {
      _rateWasDetected = true;
    }
  }

  int? _faceValueKobo() {
    final raw = _amount.text.trim();
    if (!RegExp(r'^\d{1,5}$').hasMatch(raw)) return null;
    return int.tryParse(raw)! * 100;
  }

  int? _quotedPrice(int faceValueKobo) {
    final bps = _rate?['customer_rate_bps'];
    if (bps is! int || bps <= 0) return null;
    return (faceValueKobo * bps + 9999) ~/ 10000;
  }

  String _newReference() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  int? get _owner => widget.user['id'] as int?;

  Future<void> _restorePending() async {
    final owner = _owner;
    if (owner == null) return;
    try {
      final reference = await PendingBillPurchase.read(owner, 'airtime');
      if (!mounted || reference == null || _buying) return;
      _showResult({
        'kind': 'purchase',
        'service': 'airtime',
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
        if (owner != null) await PendingBillPurchase.clear(owner, 'airtime');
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
    final faceValue = _faceValueKobo();
    final quoted = faceValue == null ? null : _quotedPrice(faceValue);
    if (faceValue == null || quoted == null || _rate == null) return;
    final network = '${_rate!['network']}';
    final recipient = _phone.text.trim();
    final balance = widget.balance;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Confirm purchase',
                      style: Theme.of(sheetContext).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(sheetContext, false),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Center(child: Chip(label: Text(network))),
              const SizedBox(height: 6),
              const Text('Airtime purchase', textAlign: TextAlign.center),
              Text(
                formatNaira(quoted),
                textAlign: TextAlign.center,
                style: Theme.of(sheetContext).textTheme.headlineSmall,
              ),
              const Center(child: Chip(label: Text('Payment from wallet'))),
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      SummaryLine('Network provider', network),
                      SummaryLine('Recipient', recipient),
                      SummaryLine('Airtime amount', formatNaira(faceValue)),
                      SummaryLine(
                        quoted < faceValue ? 'Discount' : 'Service fee',
                        formatNaira((quoted - faceValue).abs()),
                      ),
                      const Divider(),
                      SummaryLine('Total debit', formatNaira(quoted)),
                      if (balance != null && balance >= quoted)
                        SummaryLine(
                          'Balance after purchase',
                          formatNaira(balance - quoted),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3DD),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Check the recipient number. Completed airtime purchases may not be reversible.',
                  style: TextStyle(color: Color(0xFF7B4600)),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => Navigator.pop(sheetContext, true),
                icon: const Icon(Icons.lock_outline),
                label: Text('Confirm & pay ${formatNaira(quoted)}'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(sheetContext, false),
                child: const Text('Cancel transaction'),
              ),
            ],
          ),
        ),
      ),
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
        final unresolved = await PendingBillPurchase.read(owner, 'airtime');
        if (!mounted) return;
        if (unresolved != null) {
          _showResult({
            'kind': 'purchase',
            'service': 'airtime',
            'reference': unresolved,
            'status': 'pending',
          });
          return;
        }
        await PendingBillPurchase.save(owner, 'airtime', _reference!);
      }
      final result = await widget.api.send(
        'POST',
        'purchases/airtime',
        token: widget.token,
        body: {
          'reference': _reference!,
          'rate_id': '${_rate!['id']}',
          'amount': _amount.text.trim(),
          'quoted_price': '$quoted',
          'phone': _phone.text.trim(),
          'pin': _pin.text,
        },
      );
      if (!mounted) return;
      final resultItem = <String, dynamic>{
        'reference': _reference,
        ...result,
        'kind': 'purchase',
        'service': 'airtime',
        'face_value': faceValue,
        'fee': quoted - faceValue,
        'total': quoted,
      };
      if (owner != null &&
          ['successful', 'failed'].contains(result['status'])) {
        await PendingBillPurchase.clear(owner, 'airtime');
      }
      if (!mounted) return;
      _reference = null;
      _pin.clear();
      if (!mounted) return;
      _showResult(resultItem);
    } on ApiFailure catch (failure) {
      if (mounted && failure.status == null && _reference != null) {
        _showResult({
          'kind': 'purchase',
          'service': 'airtime',
          'reference': _reference,
          'status': 'pending',
        });
        return;
      }
      final owner = _owner;
      if (owner != null) await PendingBillPurchase.clear(owner, 'airtime');
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _buying = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: 'Buy airtime',
    body: _loading
        ? const Padding(
            padding: AppTheme.pagePadding,
            child: LoadingSkeleton(label: 'Loading service'),
          )
        : RefreshIndicator(
            onRefresh: () => _loadCatalog(forceRefresh: true),
            child: ListView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: AppTheme.pagePadding,
              children: [
                if (_error != null) _AirtimeMessage(_error!, warning: true),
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
                  _AirtimeMessage(_notice!, warning: !_available),
                Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PurchaseBalance(widget.balance),
                      const SizedBox(height: 18),
                      PurchaseSteps(
                        stage: _step,
                        stages: const ['Recipient', 'Amount', 'Confirm'],
                      ),
                      const SizedBox(height: 22),
                      if (_step == 0) ...[
                        Text(
                          '1. Recipient',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _AirtimeRecipientChoice(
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
                              child: _AirtimeRecipientChoice(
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
                        Text(
                          'Choose a network',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 10),
                        NetworkLogoSelector(
                          networks: _rates
                              .map((rate) => rate['network'] as String?)
                              .whereType<String>()
                              .toList(),
                          selectedNetwork: _rate?['network'] as String?,
                          enabled:
                              !_buying && _available && _selfRecipient != null,
                          onSelected: (network) {
                            final selected = _rates
                                .where((rate) => rate['network'] == network)
                                .firstOrNull;
                            setState(() {
                              _rate = selected;
                              _rateWasDetected = false;
                              _reference = null;
                              _error = null;
                              _notice = null;
                            });
                          },
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed:
                              _buying ||
                                  !_available ||
                                  _rate == null ||
                                  _selfRecipient == null
                              ? null
                              : _continueToAmount,
                          icon: const Icon(Icons.arrow_forward),
                          label: const Text('Continue'),
                        ),
                      ] else ...[
                        Text(
                          'Recipient details',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Card(
                          margin: EdgeInsets.zero,
                          child: ListTile(
                            leading: const Icon(
                              Icons.sim_card_outlined,
                              color: Color(0xFF05705F),
                            ),
                            title: Text(_phone.text),
                            subtitle: Text('${_rate?['network'] ?? ''}'),
                            trailing: TextButton(
                              onPressed: _buying
                                  ? null
                                  : () => setState(() {
                                      _pin.clear();
                                      _step = 0;
                                    }),
                              child: const Text('Change'),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        TextFormField(
                          controller: _amount,
                          enabled: !_buying,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Airtime amount',
                            prefixText: '\u20A6 ',
                            hintText: '500',
                          ),
                          validator: (value) {
                            final amount = _faceValueKobo();
                            final min = _rate?['minimum_amount'];
                            final max = _rate?['maximum_amount'];
                            if (amount == null) {
                              return 'Enter a whole-naira amount.';
                            }
                            if (min is int && amount < min ||
                                max is int && amount > max) {
                              return 'Enter an amount within ₦${((min as int? ?? 0) / 100).round()}–₦${((max as int? ?? 0) / 100).round()}.';
                            }
                            return null;
                          },
                          onChanged: (_) => setState(() {
                            _reference = null;
                            _pin.clear();
                            _step = 1;
                          }),
                        ),
                        const SizedBox(height: 10),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final columns = constraints.maxWidth < 250 ? 2 : 3;
                            return Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final amount in const [
                                  50,
                                  100,
                                  200,
                                  500,
                                  1000,
                                  2000,
                                ])
                                  SizedBox(
                                    width:
                                        (constraints.maxWidth -
                                            (columns - 1) * 8) /
                                        columns,
                                    child: ChoiceChip(
                                      label: Text(formatNaira(amount * 100)),
                                      selected:
                                          _faceValueKobo() == amount * 100,
                                      onSelected: _buying
                                          ? null
                                          : (_) => setState(() {
                                              _amount.text = '$amount';
                                              _reference = null;
                                              _pin.clear();
                                              _step = 1;
                                            }),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 14),
                        if (_faceValueKobo() case final int amount)
                          if (_quotedPrice(amount) case final int total)
                            Card(
                              margin: EdgeInsets.zero,
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'Purchase summary',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      'Airtime amount: ${formatNaira(amount)}',
                                    ),
                                    Text(
                                      '${total < amount ? 'Discount' : 'Service fee'}: ${formatNaira((total - amount).abs())}',
                                    ),
                                    const Divider(height: 24),
                                    Text(
                                      'Total to pay: ${formatNaira(total)}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    if (widget.balance case final int balance)
                                      Text(
                                        balance >= total
                                            ? 'Balance after purchase: ${formatNaira(balance - total)}'
                                            : 'Insufficient wallet balance',
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        const SizedBox(height: 16),
                        if (_step == 1)
                          FilledButton(
                            onPressed: _buying
                                ? null
                                : () {
                                    if (_form.currentState!.validate()) {
                                      FocusScope.of(context).unfocus();
                                      setState(() => _step = 2);
                                    }
                                  },
                            child: const Text('Continue to confirmation'),
                          ),
                        if (_step == 2) ...[
                          PinKeypadField(
                            controller: _pin,
                            enabled: !_buying && _hasTransactionPin,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'Enter transaction PIN to buy',
                              counterText: '',
                            ),
                            validator: (value) =>
                                _hasTransactionPin &&
                                    !RegExp(r'^[0-9]{4}$').hasMatch(value ?? '')
                                ? 'Enter your 4-digit transaction PIN.'
                                : null,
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
                                    !_available ||
                                    _rate == null ||
                                    !_hasTransactionPin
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
                            label: Text(
                              _buying ? 'Processing...' : 'Buy airtime',
                            ),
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

class _AirtimeRecipientChoice extends StatelessWidget {
  const _AirtimeRecipientChoice({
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

class _AirtimeContactPicker extends StatefulWidget {
  const _AirtimeContactPicker({required this.contacts});
  final List<Contact> contacts;

  @override
  State<_AirtimeContactPicker> createState() => _AirtimeContactPickerState();
}

class _AirtimeContactPickerState extends State<_AirtimeContactPicker> {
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
                  final query = _search.text.toLowerCase();
                  final contacts = widget.contacts
                      .where(
                        (contact) =>
                            contact.phones.isNotEmpty &&
                            ((contact.displayName ?? '').toLowerCase().contains(
                                  query,
                                ) ||
                                contact.phones.any(
                                  (phone) => phone.number.contains(query),
                                )),
                      )
                      .toList();
                  if (contacts.isEmpty) {
                    return const Center(
                      child: Text('No contacts with phone numbers found.'),
                    );
                  }
                  return ListView.builder(
                    itemCount: contacts.length,
                    itemBuilder: (context, index) {
                      final contact = contacts[index];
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

class _AirtimeMessage extends StatelessWidget {
  const _AirtimeMessage(this.message, {required this.warning});
  final String message;
  final bool warning;

  @override
  Widget build(BuildContext context) => MessageState(
    message,
    icon: warning ? Icons.error_outline : Icons.info_outline,
  );
}
