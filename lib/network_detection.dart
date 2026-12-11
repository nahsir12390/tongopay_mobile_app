/// Prefix mapping shared with the TongoPay web purchase forms.
String? detectNigerianMobileNetwork(String value) {
  var phone = value.replaceAll(RegExp(r'\D'), '');
  if (phone.startsWith('234') && phone.length >= 13) {
    phone = '0${phone.substring(3)}';
  }
  if (phone.length < 4) return null;

  const prefixes = <String, Set<String>>{
    'mtn': {
      '0703',
      '0704',
      '0706',
      '0707',
      '0803',
      '0806',
      '0810',
      '0813',
      '0814',
      '0816',
      '0903',
      '0906',
      '0913',
      '0916',
    },
    'airtel': {
      '0701',
      '0708',
      '0802',
      '0808',
      '0812',
      '0901',
      '0902',
      '0904',
      '0907',
      '0911',
      '0912',
    },
    'glo': {'0705', '0805', '0807', '0811', '0815', '0905', '0915'},
    '9mobile': {'0809', '0817', '0818', '0908', '0909'},
  };

  final prefix = phone.substring(0, 4);
  for (final entry in prefixes.entries) {
    if (entry.value.contains(prefix)) return entry.key;
  }
  return null;
}

String? canonicalNetworkName(String value) {
  final name = value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (name.contains('9mobile') || name.contains('etisalat')) return '9mobile';
  if (name.contains('airtel')) return 'airtel';
  if (name.contains('glo')) return 'glo';
  if (name.contains('mtn')) return 'mtn';
  return null;
}
