/// How much of a receipt line enters the pantry. Pure Dart.
library;

import '../../core/format.dart';
import '../list/units.dart';

/// Package printed in a description: "ARROZ 5KG", "LEITE 12X1L", "OVOS C/12".
class ReceiptPack {
  const ReceiptPack({this.count = 1, this.size, this.unit});

  /// Pieces inside the package.
  final int count;

  /// Weight or volume of each piece, in [unit] ('kg', 'g', 'L' or 'ml').
  final double? size;
  final String? unit;

  String get label => [
        if (count > 1) '$count${size == null ? ' un' : ''}',
        if (size != null) formatQty(size!, unit),
      ].join(' × ');
}

const _measures = {
  'kg': 'kg', 'kgs': 'kg', 'g': 'g', 'gr': 'g', 'grs': 'g', //
  'ml': 'ml', 'l': 'L', 'lt': 'L', 'lts': 'L',
};
const _number = r'(\d{1,4}(?:[.,]\d{1,3})?)';
const _measure = r'(kgs?|grs?|g|ml|lts?|l)(?![a-z0-9])';
final _multi =
    RegExp('(?<![\\w.,/])(\\d{1,3})\\s*[x*]\\s*$_number\\s*$_measure');
final _single = RegExp('(?<![\\w.,/])$_number\\s*$_measure');
final _pieces = RegExp(r'(?<![a-z0-9])c\s?/\s?(\d{1,3})(?![\d.,])'
    r'|(?<![\w.,/])(\d{1,3})\s*(?:unid|und|un|rolos?|rl)(?![a-z0-9])'
    r'|(?<![\w.,/])(\d{1,2})\s*x\s*\d{2}\s*m(?![a-z0-9])');

double _size(String number, String unit) {
  // "1.500ML" is a thousand and a half; "0.456KG" is a fraction.
  final thousands = (unit == 'g' || unit == 'ml') &&
      RegExp(r'^[1-9]\d{0,2}[.,]\d{3}$').hasMatch(number);
  return double.parse(thousands
      ? number.replaceAll(RegExp('[.,]'), '')
      : number.replaceAll(',', '.'));
}

/// Null when there is no package, or more than one reading of it ("1L C/12"
/// may be 1 or 12 litres; "LEVE 500G PAGUE 450G"): nothing is guessed.
ReceiptPack? receiptPackOf(String description) {
  final text = normalizeName(description).replaceAll('×', 'x');
  final multi = _multi.allMatches(text).toList();
  final rest = text.replaceAll(_multi, ' ');
  final single = _single.allMatches(rest).toList();
  final pieces = _pieces.allMatches(rest).toList();
  if (multi.length + single.length + pieces.length != 1) return null;

  if (pieces.isNotEmpty) {
    final m = pieces.single;
    final n = int.parse(m[1] ?? m[2] ?? m[3]!);
    return n > 1 ? ReceiptPack(count: n) : null;
  }
  final m = multi.isNotEmpty ? multi.single : single.single;
  final (number, word) =
      multi.isNotEmpty ? (m[2]!, m[3]!) : (m[1]!, m[2]!);
  final unit = _measures[word]!;
  final size = _size(number, unit);
  final count = multi.isNotEmpty ? int.parse(m[1]!) : 1;
  return size <= 0 || count < 1
      ? null
      : ReceiptPack(count: count, size: size, unit: unit);
}

class StockEntry {
  const StockEntry(this.qty, {this.math, this.packages});

  /// In the pantry's unit. Null when it cannot be known.
  final double? qty;

  /// The account to show, "2 × 5 kg = 10 kg". Null when it is just [qty].
  final String? math;

  /// Set when the pantry counts in "un" and the package has several pieces:
  /// [qty] counts packages and this one counts pieces. The user decides.
  final double? packages;

  bool get needsAnswer => qty == null || packages != null;
}

const _packages = {'un', 'pct', 'cx'};

double _round(double v) => (v * 1000).round() / 1000;

/// Same results as `stockQty`, used when closing from the list, plus what only
/// a receipt has: size in the middle of the text, "12X1L" and "C/12".
StockEntry stockEntry({
  required double qty,
  required String unit,
  required String pantryUnit,
  required ReceiptPack? pack,
}) {
  String account(double result) =>
      '${formatQty(qty)} × ${pack!.label} = ${formatQty(result, pantryUnit)}';
  final boughtPackages = _packages.contains(unit);
  final several = pack != null && pack.count > 1;

  if (boughtPackages && pantryUnit == 'dz') {
    // One "UN" on a receipt is a package of eggs, not one egg.
    if (!several || pack.size != null) return const StockEntry(null);
    final v = _round(qty * pack.count / 12);
    return StockEntry(v, math: account(v));
  }
  if (boughtPackages && pantryUnit == 'un' && several) {
    return StockEntry(qty, packages: _round(qty * pack.count));
  }
  final direct = convertQty(qty, unit, pantryUnit);
  if (direct != null) {
    final converted = direct != qty;
    return StockEntry(direct,
        math: converted
            ? '${formatQty(qty, unit)} = ${formatQty(direct, pantryUnit)}'
            : null);
  }
  if (!boughtPackages || pack?.size == null) return const StockEntry(null);
  final v = convertQty(qty * pack!.count * pack.size!, pack.unit!, pantryUnit);
  return v == null ? const StockEntry(null) : StockEntry(v, math: account(v));
}
