import 'package:intl/intl.dart';

final _money = NumberFormat.currency(locale: 'pt_BR', symbol: r'R$');
final _qty = NumberFormat('#,##0.###', 'pt_BR');

String formatCents(int cents) => _money.format(cents / 100);

String formatQty(double qty, [String? unit]) =>
    unit == null ? _qty.format(qty) : '${_qty.format(qty)} $unit';

final _thousands = RegExp(r'^[1-9]\d{0,2}(\.\d{3})+$');

/// Accepts "1,5", "1.5", "1.234,5" and, as Brazilians write it, "1.000" for a
/// thousand ("0.456" is still a fraction). Returns null for anything else.
double? parseQty(String text) {
  var t = text.trim();
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (_thousands.hasMatch(t)) {
    t = t.replaceAll('.', '');
  }
  final v = double.tryParse(t);
  return v == null || !v.isFinite || v < 0 ? null : v;
}

const _accents = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', //
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', //
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', //
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', //
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ç': 'c', 'ñ': 'n',
};

/// Lowercase, no accents, single spaces: the key used to compare names.
String normalizeName(String s) => s
    .toLowerCase()
    .split('')
    .map((c) => _accents[c] ?? c)
    .join()
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
