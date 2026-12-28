import '../../core/format.dart';

/// One product understood from what the person typed. Pure data.
class ParsedEntry {
  const ParsedEntry({
    required this.name,
    this.qty = 1,
    this.unit,
    this.packSize,
    this.packUnit,
    this.hasQty = false,
  });

  /// As typed, without quantity and package.
  final String name;
  final double qty;

  /// Null when the person did not write a unit.
  final String? unit;

  /// Package written after the name: "café 500g" -> 500, "g".
  final double? packSize;
  final String? packUnit;

  /// Whether a quantity was written (a bare "leite" means 1).
  final bool hasQty;

  /// Name shown in the list: "café 500 g".
  String get label =>
      packSize == null ? name : '$name ${formatQty(packSize!, packUnit)}';

  ParsedEntry copyWith({String? name, double? qty}) => ParsedEntry(
    name: name ?? this.name,
    qty: qty ?? this.qty,
    unit: unit,
    packSize: packSize,
    packUnit: packUnit,
    hasQty: hasQty,
  );

  @override
  String toString() => '$label × $qty${unit == null ? '' : ' $unit'}';
}

const _measures = {
  'kg': 'kg', 'kgs': 'kg', 'quilo': 'kg', 'quilos': 'kg', 'kilo': 'kg', //
  'kilos': 'kg',
  'g': 'g', 'gr': 'g', 'grs': 'g', 'grama': 'g', 'gramas': 'g', //
  'ml': 'ml', 'l': 'L', 'lt': 'L', 'lts': 'L', 'litro': 'L', 'litros': 'L',
};

const _counts = {
  'un': 'un', 'und': 'un', 'unid': 'un', 'unidade': 'un', 'unidades': 'un', //
  'pct': 'pct', 'pcts': 'pct', 'pacote': 'pct', 'pacotes': 'pct', //
  'cx': 'cx', 'cxs': 'cx', 'caixa': 'cx', 'caixas': 'cx', //
};

const _dozens = {'dz', 'duzia', 'duzias'};

const _words = <String, double>{
  'um': 1, 'uma': 1, 'dois': 2, 'duas': 2, 'tres': 3, 'quatro': 4, //
  'cinco': 5, 'seis': 6, 'sete': 7, 'oito': 8, 'nove': 9, 'dez': 10, //
  'onze': 11, 'doze': 12,
};

/// Comma, semicolon and line break separate items; a comma between two digits
/// is a decimal ("1,5 kg").
final _separator = RegExp(r'[;\n\r]|(?<!\d),|,(?!\d)');

/// Pieces of [text] exactly as typed (may be empty).
List<String> splitEntries(String text) => text.split(_separator);

/// Understands everything in [text]. Never rejects: when in doubt the whole
/// piece becomes the name, quantity 1. Repeated products are added up.
List<ParsedEntry> parseQuickAdd(String text) {
  final out = <ParsedEntry>[];
  for (final piece in splitEntries(text)) {
    final entry = parseEntry(piece);
    if (entry == null) continue;
    final i = out.indexWhere(
      (o) => nameKey(o.label) == nameKey(entry.label) && o.unit == entry.unit,
    );
    if (i < 0) {
      out.add(entry);
    } else {
      out[i] = ParsedEntry(
        name: out[i].name,
        qty: out[i].qty + entry.qty,
        unit: out[i].unit,
        packSize: out[i].packSize,
        packUnit: out[i].packUnit,
        hasQty: true,
      );
    }
  }
  return out;
}

final _leading = RegExp(
  r'^(1/2|\d{1,3}(?:\.\d{3})+(?:,\d+)?|\d+(?:[.,]\d+)?)\s*([x×]\s+)?(.*)$',
);
final _timesAfter = RegExp(r'^(.+?)\s+[x×]\s*(\d{1,3})$', caseSensitive: false);
final _timesBefore = RegExp(
  r'^(.+?)\s+(\d{1,3})\s*[x×]$',
  caseSensitive: false,
);
final _trailing = RegExp(
  r'^(.+?)\s+(\d{1,3}(?:\.\d{3})+(?:,\d+)?|\d+(?:[.,]\d+)?)\s*([^\s\d.,]+)\.?$',
);
final _trailingCount = RegExp(r'^(.*[^\d\s]\S*)\s+(\d{1,2})$');
final _hasLetter = RegExp(r'\p{L}', unicode: true);

double? _number(String s) => s == '1/2' ? 0.5 : parseQty(s);

/// Null only when there is nothing but spaces.
ParsedEntry? parseEntry(String piece) {
  final text = piece.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty) return null;
  final asName = ParsedEntry(name: text);

  var rest = text;
  double? qty;
  String? unit;
  var glued = false;

  // Leading quantity: digits, or a number written out.
  final m = _leading.firstMatch(text.replaceFirst(RegExp('^½'), '1/2'));
  if (m != null) {
    qty = _number(m[1]!);
    rest = m[3]!;
    glued = m[2] == null && !text.startsWith(RegExp(r'[\d.,/½]+\s'));
  } else {
    final parts = text.split(' ');
    final first = normalizeName(parts.first);
    if (parts.length > 1) {
      final second = normalizeName(parts[1]);
      if (first == 'meio' || first == 'meia') {
        if (_measures.containsKey(second) || _dozens.contains(second)) {
          qty = 0.5;
        }
      } else if (_dozens.contains(first)) {
        qty = 1;
        parts.insert(0, '');
      } else {
        qty = _words[first];
      }
      if (qty != null) rest = parts.skip(1).join(' ');
    }
  }

  if (qty != null) {
    // "x2 …", "3 em 1 …", "1000 folhas": not a quantity.
    if (qty <= 0 || rest.isEmpty || normalizeName(rest).startsWith('em ')) {
      return asName;
    }
    final space = rest.indexOf(' ');
    final word = normalizeName(space < 0 ? rest : rest.substring(0, space))
        .replaceAll('.', '');
    final known =
        _measures[word] ??
        _counts[word] ??
        (_dozens.contains(word) ? 'dz' : null);
    if (known != null) {
      if (space < 0) return asName; // only a measure, no product
      rest = rest.substring(space + 1);
      unit = known;
      if (normalizeName(rest).startsWith('de ')) rest = rest.substring(3);
      if (known == 'dz') {
        qty *= 12;
        unit = 'un';
      }
    } else if (glued || qty > 999 || qty != qty.roundToDouble()) {
      return asName; // "7up", "2.0 alguma coisa"
    }
    if (!_hasLetter.hasMatch(rest)) return asName;
  }

  // "arroz 5kg x2"
  final times = _timesAfter.firstMatch(rest) ?? _timesBefore.firstMatch(rest);
  if (times != null && qty == null) {
    final n = double.parse(times[2]!);
    if (n > 0) {
      qty = n;
      rest = times[1]!;
    }
  }

  // "café 500g" (package) or "café 2 pacotes" (quantity).
  double? packSize;
  String? packUnit;
  final t = _trailing.firstMatch(rest);
  if (t != null && _hasLetter.hasMatch(t[1]!)) {
    final n = _number(t[2]!);
    final word = normalizeName(t[3]!);
    if (n != null && n > 0) {
      if (_measures.containsKey(word)) {
        packSize = n;
        packUnit = _measures[word];
        rest = t[1]!;
      } else if (qty == null &&
          (_counts.containsKey(word) || _dozens.contains(word))) {
        qty = _dozens.contains(word) ? n * 12 : n;
        unit = _counts[word] ?? 'un';
        rest = t[1]!;
      }
    }
  }

  // "leite 2"
  if (qty == null && packSize == null) {
    final c = _trailingCount.firstMatch(rest);
    final n = c == null ? 0 : int.parse(c[2]!);
    if (c != null && n > 0 && n <= 20 && _hasLetter.hasMatch(c[1]!)) {
      qty = n.toDouble();
      rest = c[1]!;
    }
  }

  return ParsedEntry(
    name: rest.trim(),
    qty: qty ?? 1,
    unit: unit,
    packSize: packSize,
    packUnit: packUnit,
    hasQty: qty != null,
  );
}

/// Package written in a list item's name: "Arroz 5 kg" -> (5, "kg").
(double, String)? packOf(String name) {
  final e = parseEntry('1 $name');
  return e?.packSize == null ? null : (e!.packSize!, e.packUnit!);
}

final _spacedMeasure = RegExp(r'(\d) (kg|g|ml|l)\b');

/// Key used only to compare names: no accents, lowercase, singular.
String nameKey(String name) =>
    normalizeName(name)
        .split(' ')
        .map(_singular)
        .join(' ')
        .replaceAllMapped(_spacedMeasure, (m) => '${m[1]}${m[2]}');

String _singular(String w) {
  if (w.length <= 3 || !w.endsWith('s') || w.endsWith('ss')) return w;
  String cut(int n, [String add = '']) => w.substring(0, w.length - n) + add;
  if (w.endsWith('oes') || w.endsWith('aes')) return cut(3, 'ao');
  if (w.endsWith('ais')) return cut(2, 'l');
  if (w.endsWith('eis')) return cut(2, 'l');
  if (w.endsWith('ns')) return cut(2, 'm');
  if (w.endsWith('res') || w.endsWith('zes')) return cut(2);
  return cut(1);
}
