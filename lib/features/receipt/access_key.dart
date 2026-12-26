/// NFC-e access key and QR code helpers. Pure Dart, no network.
library;

const _ufCodes = {
  11, 12, 13, 14, 15, 16, 17, 21, 22, 23, 24, 25, 26, 27, 28, 29, //
  31, 32, 33, 35, 41, 42, 43, 50, 51, 52, 53,
};

/// Modulo 11 check digit over the first 43 characters (weights 2..9 from the
/// right). Letters, possible in the alphanumeric CNPJ, count as ASCII - 48.
int accessKeyCheckDigit(String first43) {
  var sum = 0, weight = 2;
  for (var i = first43.length - 1; i >= 0; i--) {
    sum += (first43.codeUnitAt(i) - 48) * weight;
    weight = weight == 9 ? 2 : weight + 1;
  }
  final rest = sum % 11;
  return rest < 2 ? 0 : 11 - rest;
}

/// UF (2) + YYMM (4) + CNPJ (14) + model (2) + serial, number, code + digit.
final _keyShape = RegExp(r'^\d{6}[0-9A-Z]{12}\d{26}$');

bool isValidAccessKey(String key) {
  if (!_keyShape.hasMatch(key)) return false;
  final month = int.parse(key.substring(4, 6));
  final model = key.substring(20, 22);
  return _ufCodes.contains(int.parse(key.substring(0, 2))) &&
      month >= 1 &&
      month <= 12 &&
      (model == '65' || model == '55') &&
      accessKeyCheckDigit(key.substring(0, 43)) == int.parse(key[43]);
}

/// Finds the key in a QR code payload (URL of any version) or in typed text.
String? extractAccessKey(String raw) {
  final candidates = <String>[
    raw.replaceAll(RegExp(r'[\s.\-]'), ''),
    for (final m in RegExp(r'(?<![0-9A-Za-z])[0-9A-Za-z]{44}(?![0-9A-Za-z])')
        .allMatches(raw))
      m[0]!,
  ];
  for (final c in candidates) {
    final key = c.toUpperCase();
    if (isValidAccessKey(key)) return key;
  }
  return null;
}

/// Address of the official query that came in the QR code, always https and
/// only on a Brazilian government host (`*.gov.br`). Null for anything else.
/// Some states still print `http://`: the same address is opened over https.
Uri? officialQueryUri(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || !uri.hasAuthority || uri.userInfo.isNotEmpty) return null;
  if (uri.scheme != 'https' && uri.scheme != 'http') return null;
  if (uri.hasPort && uri.port != 443 && uri.port != 80) return null;
  final host = uri.host.toLowerCase();
  if (!RegExp(r'^([a-z0-9-]+\.)+gov\.br$').hasMatch(host)) return null;
  return Uri(
    scheme: 'https',
    host: host,
    path: uri.path,
    query: uri.hasQuery ? uri.query : null,
  );
}

bool isValidCnpj(String digits) {
  if (!RegExp(r'^\d{14}$').hasMatch(digits)) return false;
  if (digits.split('').toSet().length == 1) return false;
  int dv(int n) {
    var sum = 0, weight = 2;
    for (var i = n - 1; i >= 0; i--) {
      sum += int.parse(digits[i]) * weight;
      weight = weight == 9 ? 2 : weight + 1;
    }
    final rest = sum % 11;
    return rest < 2 ? 0 : 11 - rest;
  }

  return dv(12) == int.parse(digits[12]) && dv(13) == int.parse(digits[13]);
}
