/// Turns OCR text of a Brazilian NFC-e receipt into items and totals.
///
/// Pure Dart. A value that was not read stays null: nothing is ever computed
/// to fill a gap, only to check what was read.
library;

import 'access_key.dart';
import 'receipt_rows.dart';

export 'receipt_rows.dart' show OcrFragment, ReceiptRow, buildRows, mergePages;

enum ItemIssue {
  missingName('Nome não lido'),
  missingQty('Quantidade não lida'),
  missingUnit('Unidade não lida'),
  missingUnitPrice('Valor unitário não lido'),
  missingTotal('Total do item não lido'),
  mathMismatch('Quantidade × unitário não bate com o total'),
  uncertainDigits('Número com leitura duvidosa'),
  possibleDuplicate('Pode estar repetido entre as fotos');

  const ItemIssue(this.label);
  final String label;
}

class ParsedItem {
  const ParsedItem({
    required this.description,
    required this.rawText,
    this.sequence,
    this.code,
    this.qty,
    this.unit,
    this.unitPriceE4,
    this.totalCents,
    this.discountCents = 0,
    this.issues = const {},
  });

  final String description, rawText;
  final int? sequence;
  final String? code;
  final double? qty;

  /// App unit ('un', 'kg', 'pct'...). Null when not read.
  final String? unit;

  /// Unit price in 1/10000 of a real: receipts print up to 4 decimals.
  final int? unitPriceE4;

  /// Printed total of the line, before [discountCents].
  final int? totalCents;

  /// Discount printed right below this item.
  final int discountCents;
  final Set<ItemIssue> issues;

  bool get needsReview => issues.isNotEmpty;

  ParsedItem _discounted(int cents) => ParsedItem(
        description: description,
        rawText: rawText,
        sequence: sequence,
        code: code,
        qty: qty,
        unit: unit,
        unitPriceE4: unitPriceE4,
        totalCents: totalCents,
        discountCents: discountCents + cents,
        issues: issues,
      );
}

class ParsedReceipt {
  const ParsedReceipt({
    this.items = const [],
    this.discountCents = 0,
    this.surchargeCents = 0,
    this.totalCents,
    this.paidCents,
    this.changeCents,
    this.market,
    this.cnpj,
    this.date,
    this.accessKey,
    this.warnings = const [],
    this.unreadRows = const [],
  });

  final List<ParsedItem> items;

  /// All discounts, including those already linked to an item.
  final int discountCents;
  final int surchargeCents;

  /// Amount due, after discounts, as read. Null when not read.
  final int? totalCents;

  /// Sum of the payment lines (may exceed the total when there is change).
  final int? paidCents;
  final int? changeCents;
  final String? market, cnpj, accessKey;
  final DateTime? date;
  final List<String> warnings;

  /// Rows in the items area that could not be understood.
  final List<String> unreadRows;

  /// Sum of the totals that were read.
  int get itemsSumCents => items.fold(0, (s, i) => s + (i.totalCents ?? 0));

  /// Items - discounts + surcharges - total. Null without a total.
  int? get differenceCents => totalCents == null
      ? null
      : itemsSumCents - discountCents + surchargeCents - totalCents!;
}

/// True when qty x unit price gives the total, allowing one cent because some
/// registers round and others truncate.
bool lineMathMatches(double qty, int unitPriceE4, int totalCents) =>
    (qty * unitPriceE4 / 100 - totalCents).abs() <= 1.000001;

/// Reads "1.234,56", "12.90", "O,99" (OCR letters). Two decimals or more are
/// required: "1290" is not assumed to be 12,90. Result in 1/10000.
int? parseMoneyE4(String raw) {
  final t = fixDigits(raw).replaceAll(' ', '');
  final m = RegExp(r'^(\d+(?:[.,]\d{3})*)[.,](\d{2,4})$').firstMatch(t);
  if (m == null || t.length > 14) return null;
  final whole = int.parse(m[1]!.replaceAll(RegExp(r'[.,]'), ''));
  return whole * 10000 + int.parse(m[2]!.padRight(4, '0'));
}

int? parseMoneyCents(String raw) {
  final v = parseMoneyE4(raw);
  return v == null ? null : (v / 100).round();
}

/// Letters that thermal print OCR confuses with digits.
String fixDigits(String s) => s
    .replaceAll(RegExp('[OoQD]'), '0')
    .replaceAll(RegExp(r'[Il|!]'), '1')
    .replaceAll('S', '5')
    .replaceAll('Z', '2')
    .replaceAll('B', '8');

const _d = r'[0-9OoQDIl|SZB]';
const _money = '(?:$_d{1,3}(?:\\.$_d{3})+|$_d{1,6})[.,]$_d{2,4}(?![0-9])';
const _qty = '(?:$_d{1,4}[.,]$_d{1,4}|$_d{1,5})';

/// Printed unit -> app unit. Includes usual misreadings of UN and KG.
const _units = <String, String>{
  'UNIDADE': 'un', 'UNID': 'un', 'UND': 'un', 'UNI': 'un', 'UN': 'un', //
  'UM': 'un', 'UH': 'un', 'VN': 'un', 'LN': 'un', 'U': 'un', //
  'KGS': 'kg', 'KG': 'kg', 'K6': 'kg', 'KQ': 'kg', 'XG': 'kg', 'QUILO': 'kg',
  'GR': 'g', 'G': 'g', 'LT': 'L', 'L': 'L', 'ML': 'ml', //
  'PCT': 'pct', 'PCTE': 'pct', 'PC': 'pct', 'PT': 'pct', 'CX': 'cx', //
  'DZ': 'dz', 'DUZIA': 'dz', 'BD': 'un', 'BDJ': 'un', 'BJ': 'un', //
  'FD': 'un', 'SC': 'un', 'GF': 'un', 'GRF': 'un', 'LTA': 'un', 'LA': 'un',
  'FR': 'un', 'MC': 'un', 'MÇ': 'un', 'RL': 'un', 'PAR': 'un', 'CJ': 'un',
  'KIT': 'un', 'TB': 'un', 'PÇ': 'un', 'EA': 'un', 'SH': 'un', 'CT': 'cx',
};
final _unitPattern =
    (_units.keys.toList()..sort((a, b) => b.length.compareTo(a.length)))
        .join('|');

/// Approximate taxes or tax code between or after the values.
const _tax = r'(?:\([^)]*\)?|\[[^\]]*\]?|[A-Z]{1,2}\d{0,2}(?:[.,]\d{1,2})?%?'
    r'|\d{1,2}(?:[.,]\d{1,2})?%|[*#+])';

final _saleLine = RegExp(
  '(?:^|[\\s(])($_qty)\\s*'
  '(?:($_unitPattern)(?=[\\sXx*.:]|[0-9]|\$)\\.?\\s*([Xx*]?)|([Xx*]))'
  '\\s*[:.]?\\s*(?:R\\\$\\s*)?($_money)'
  '(?:\\s*=?\\s*(?:$_tax\\s*){0,2}(?:R\\\$\\s*)?($_money))?'
  '\\s*(?:$_tax\\s*){0,2}\$',
  caseSensitive: true,
);

/// Same layout with no unit and no "X": only trusted when the math matches.
final _bareSaleLine =
    RegExp('(?:^|\\s)($_qty)\\s+($_money)\\s+($_money)\\s*(?:$_tax\\s*)?\$');

/// "UN X 5,90 5,90" with an unreadable quantity.
final _noQtySale = RegExp(
  '(?:^|\\s)($_unitPattern)\\s*[Xx*]\\s*($_money)'
  '(?:\\s*(?:$_tax\\s*){0,2}($_money))?\\s*(?:$_tax\\s*){0,2}\$',
);
final _trailingMoney = RegExp('(?:^|\\s)(-?)\\s*($_money)\\s*(-?)\\s*'
    '(?:[A-Z]{1,2}\\d{0,2})?\$');
final _anyMoney = RegExp('(?<![0-9A-Za-z.,])($_money)(?![A-Za-z%])');

class _Sale {
  _Sale(this.prefix, this.qty, this.unit, this.unitE4, this.totalCents,
      this.corrected);
  final String prefix;
  final double? qty;
  final String? unit;
  final int? unitE4, totalCents;
  final bool corrected;
}

/// Keyword view of a row: upper case, no accents, digits inside words fixed.
String _words(String s) {
  const accents = {
    'Á': 'A', 'À': 'A', 'Â': 'A', 'Ã': 'A', 'É': 'E', 'Ê': 'E', 'Í': 'I', //
    'Ó': 'O', 'Ô': 'O', 'Õ': 'O', 'Ú': 'U', 'Ü': 'U', 'Ç': 'C',
  };
  final up = s.toUpperCase().split('').map((c) => accents[c] ?? c).join();
  return up.replaceAllMapped(RegExp(r'[A-Z0-9]+'), (m) {
    final w = m[0]!;
    if (RegExp(r'[A-Z]').allMatches(w).length < 2) return w;
    return w.replaceAll('0', 'O').replaceAll('1', 'I').replaceAll('5', 'S');
  });
}

String _clean(String s) => s
    .replaceAll(RegExp('[×✕╳]'), 'X')
    .replaceAll(RegExp(r'[“”"´`]'), '')
    // Labels of the web/A4 layout: "Qtde.:2 UN: UN Vl. Unit.: 5,00".
    .replaceAll(
        RegExp(r'\b(?:Qtde?|UN|Vl\.?\s*Unit|Vl\.?\s*Total)\.?\s*:',
            caseSensitive: false),
        ' ')
    // "12 ,90" and "12, 90" are one number split by the OCR.
    .replaceAllMapped(RegExp(r'(\d)\s+([.,]\d{2,4})(?!\d)'),
        (m) => '${m[1]}${m[2]}')
    .replaceAllMapped(RegExp(r'(\d[.,])\s+(\d{2,3})(?![\d.,])'),
        (m) => '${m[1]}${m[2]}')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

bool _hasDigit(String s) => RegExp(r'\d').hasMatch(s);

/// True when a letter had to be read as a digit.
bool _wasFixed(String? s) => s != null && s != fixDigits(s);

double? _parseQty(String raw) {
  if (!_hasDigit(raw) && !RegExp(r'^[Il|]$').hasMatch(raw)) return null;
  final v = double.tryParse(fixDigits(raw).replaceAll(',', '.'));
  return v == null || v <= 0 ? null : v;
}

_Sale? _matchSale(String row) {
  // The unit is searched in upper case, but "l" must survive as a digit.
  final text = row.replaceAllMapped(
      RegExp(r'[a-z]{2,}|(?<=\d\s?)[a-km-z]\b|(?<=\s)x(?=\s?\d)'),
      (m) => m[0]!.toUpperCase());

  for (var from = 0; from < text.length;) {
    final m = _saleLine.firstMatch(text.substring(from));
    if (m == null) break;
    if (_parseQty(m[1]!) != null && _hasDigit(m[5]!)) {
      final total = m[6] != null && _hasDigit(m[6]!) ? m[6] : null;
      return _Sale(
        text.substring(0, from + m.start).trim(),
        _parseQty(m[1]!),
        m[2] == null ? null : _units[m[2]!],
        parseMoneyE4(m[5]!),
        total == null ? null : parseMoneyCents(total),
        _wasFixed(m[1]) || _wasFixed(m[5]) || _wasFixed(total),
      );
    }
    from += m.start + 1;
  }

  final bare = _bareSaleLine.firstMatch(text);
  if (bare != null) {
    final qty = _parseQty(bare[1]!);
    final unit = parseMoneyE4(bare[2]!), total = parseMoneyCents(bare[3]!);
    if (qty != null &&
        unit != null &&
        total != null &&
        lineMathMatches(qty, unit, total)) {
      return _Sale(text.substring(0, bare.start).trim(), qty, null, unit,
          total, false);
    }
  }

  final noQty = _noQtySale.firstMatch(text);
  if (noQty != null && _hasDigit(noQty[2]!)) {
    return _Sale(
      text.substring(0, noQty.start).trim(),
      null,
      _units[noQty[1]!],
      parseMoneyE4(noQty[2]!),
      noQty[3] == null ? null : parseMoneyCents(noQty[3]!),
      true,
    );
  }
  return null;
}

class _Label {
  _Label(this.description, this.sequence, this.code);
  final String description;
  final int? sequence;
  final String? code;
  bool get hasLetters => RegExp('[A-Za-zÀ-ú]{2}').hasMatch(description);
  bool get startsItem => sequence != null || code != null;
}

/// Splits "001 7891234567895 ARROZ" in sequence, code and description.
_Label _splitLabel(String raw) {
  var rest = raw
      .replaceAll(
          RegExp(r'\(?\s*C[óo]d(?:igo)?\.?:?\s*\d+\s*\)?',
              caseSensitive: false),
          ' ')
      .trim();
  int? sequence;
  String? code;
  final seq = RegExp(r'^#?(\d{1,3})[\s.\-]+(?=[0-9OIl]{3,14}(?:\s|$))')
          .firstMatch(rest) ??
      RegExp(r'^#?(0\d{2})[\s.\-]+(?=\D)').firstMatch(rest);
  if (seq != null) {
    sequence = int.parse(seq[1]!);
    rest = rest.substring(seq.end).trim();
  }
  final c = RegExp('^($_d{3,14})(?:\\s|\$)').firstMatch(rest);
  if (c != null) {
    final digits = RegExp(r'\d').allMatches(c[1]!).length;
    final sizeNotCode = RegExp('^\\d{3}\\s*(?:$_unitPattern)\\b')
        .hasMatch(rest);
    if (digits * 10 >= c[1]!.length * 6 &&
        !sizeNotCode &&
        (sequence != null || c[1]!.length >= 3)) {
      code = fixDigits(c[1]!);
      rest = rest.substring(c.end).trim();
    }
  }
  final description = rest
      .replaceAll(RegExp(r'^[\s\-*.:|?]+|[\s\-*.:|?]+$'), '')
      .toUpperCase();
  return _Label(description, sequence, code);
}

final _header = RegExp(r'(COD\w*\W.*(DESC|QTD|QTDE)|DESCRICAO.*(QTD|UN|VL|VAL)'
    r'|ITEM\W.*(COD|DESC)\w*|QTDE?\W+UN\W.*(VL|VALOR|TOTAL)'
    r'|V[LI]\W*UNIT.*V[LI]\W*(TOT|ITEM))');
final _itemCount = RegExp(r'(?:QTDE?|QUANTIDADE)\W*(?:TOTAL\W*)?(?:DE\W*)?ITE[NM]');
final _gross = RegExp(r'^(?:VALOR\W+TOTA[LI]|TOTA[LI]\b|TOTA[LI]\W*R?\$?)'
    r'(?!.*(?:TRIB|IMPOST|ITEN))');
final _due = RegExp(r'^(?:VALOR|VL|TOTAL)\W+A\W+PAGAR');
final _subtotal = RegExp(r'^SUB\W*TOTA[LI]');
final _discount =
    RegExp(r'^[\-\s]*(?:VALOR\W+)?(?:TOTAL\W+(?:DE\W+)?)?DESC(?:ONTOS?\b|\W|$)');
final _surcharge = RegExp(r'^[+\s]*ACRESC');
final _cancel = RegExp(r'\bCANCEL');
final _payment = RegExp(r'^(?:CARTAO|DINHEIRO|PIX|DEBITO|CREDITO|VALE|VOUCHER'
    r'|CHEQUE|TICKET|OUTROS|PAGAMENTO\W+INSTANTANEO|TEF)\b');
final _paid = RegExp(r'^(?:VALOR|VL|TOTAL)\W+PAGO');
final _change = RegExp(r'^(?:VALOR\W+(?:DO\W+)?)?TROCO');
final _taxInfo = RegExp(r'TRIBUT|IMPOST|IBPT|APROX');
final _paymentHeader = RegExp(r'FORMA\W+(?:DE\W+)?PAG');

int? _lastMoney(String row) {
  final all = _anyMoney
      .allMatches(row)
      .where((m) => _hasDigit(m[1]!))
      .toList();
  return all.isEmpty ? null : parseMoneyCents(all.last[1]!);
}

ParsedReceipt parseReceipt(List<List<OcrFragment>> pages) {
  final merged = mergePages([for (final p in pages) buildRows(p)]);
  return parseReceiptRows(merged.rows, extraWarnings: merged.warnings);
}

ParsedReceipt parseReceiptRows(
  List<ReceiptRow> input, {
  List<String> extraWarnings = const [],
}) {
  final rows = [
    for (final r in input)
      if (_clean(r.text).isNotEmpty)
        ReceiptRow(_clean(r.text), possibleDuplicate: r.possibleDuplicate),
  ];
  final words = [for (final r in rows) _words(r.text)];
  final sales = [for (final r in rows) _matchSale(r.text)];
  final warnings = [...extraWarnings];

  bool isFooter(int i) =>
      sales[i] == null &&
      (_itemCount.hasMatch(words[i]) ||
          _gross.hasMatch(words[i]) ||
          _due.hasMatch(words[i]) ||
          _subtotal.hasMatch(words[i]) ||
          _paymentHeader.hasMatch(words[i]));

  // Where items begin and end.
  final headerRow = [
    for (var i = 0; i < rows.length; i++)
      if (sales[i] == null &&
          _header.hasMatch(words[i]) &&
          !_itemCount.hasMatch(words[i]))
        i,
  ].firstOrNull;
  int start;
  if (headerRow != null) {
    start = headerRow + 1;
  } else {
    final firstSale = sales.indexWhere((s) => s != null);
    start = firstSale < 0 ? rows.length : firstSale;
    if (firstSale > 0 && !_splitLabel(sales[firstSale]!.prefix).hasLetters) {
      start = firstSale - 1;
    }
  }
  var end = rows.length;
  for (var i = start; i < rows.length; i++) {
    if (isFooter(i)) {
      end = i;
      break;
    }
  }
  if (headerRow == null && start == rows.length) {
    final f = List.generate(rows.length, (i) => i).where(isFooter);
    if (f.isNotEmpty) start = end = f.first;
  }

  const wrongOrder = 'Há itens depois do total. Confira a ordem das fotos.';
  for (var i = 0; i < start && i < rows.length; i++) {
    if (sales[i] == null &&
        (_due.hasMatch(words[i]) || _gross.hasMatch(words[i]))) {
      warnings.add(wrongOrder);
    }
  }

  // Items.
  final items = <ParsedItem>[];
  final unread = <String>[];
  final pending = <int>[];
  var itemDiscounts = 0;

  void emit(_Sale? sale, List<int> source, String labelText,
      {int? totalFromLabel}) {
    final label = _splitLabel(labelText);
    final qty = sale?.qty, unitE4 = sale?.unitE4;
    final total = sale?.totalCents ?? totalFromLabel;
    final math = qty != null && unitE4 != null && total != null
        ? lineMathMatches(qty, unitE4, total)
        : null;
    items.add(ParsedItem(
      description: label.description,
      rawText: [for (final i in source) rows[i].text].join('\n'),
      sequence: label.sequence,
      code: label.code,
      qty: qty,
      unit: sale?.unit,
      unitPriceE4: unitE4,
      totalCents: total,
      issues: {
        if (!label.hasLetters) ItemIssue.missingName,
        if (qty == null) ItemIssue.missingQty,
        if (qty != null && sale?.unit == null) ItemIssue.missingUnit,
        if (unitE4 == null) ItemIssue.missingUnitPrice,
        if (total == null) ItemIssue.missingTotal,
        if (math == false) ItemIssue.mathMismatch,
        // A corrected digit is trusted only if the whole line adds up.
        if ((sale?.corrected ?? false) && math != true && qty != null)
          ItemIssue.uncertainDigits,
        if (source.any((i) => rows[i].possibleDuplicate))
          ItemIssue.possibleDuplicate,
      },
    ));
  }

  String pendingText() => [for (final i in pending) rows[i].text].join(' ');

  /// A label whose quantity row never came: keep it visible, with no values
  /// other than a total printed on the same row.
  void flushPending() {
    if (pending.isEmpty) return;
    final text = pendingText();
    if (_splitLabel(text).startsItem && _splitLabel(text).hasLetters) {
      final money = _trailingMoney.firstMatch(text);
      final total = money != null && _hasDigit(money[2]!)
          ? parseMoneyCents(money[2]!)
          : null;
      emit(null, [...pending],
          total == null ? text : text.substring(0, money!.start),
          totalFromLabel: total);
    } else {
      unread.addAll([for (final i in pending) rows[i].text]);
    }
    pending.clear();
  }

  for (var i = start; i < end; i++) {
    final row = rows[i].text, w = words[i], sale = sales[i];
    if (sale == null && _header.hasMatch(w)) continue;
    if (sale == null && _cancel.hasMatch(w)) {
      flushPending();
      unread.add(row);
      warnings.add('Há item cancelado no cupom. Confira se ele deve sair.');
      continue;
    }
    final money = _trailingMoney.firstMatch(row);
    final negative =
        money != null && (money[1]!.isNotEmpty || money[3]!.isNotEmpty);
    if (sale == null && (_discount.hasMatch(w) || negative)) {
      flushPending();
      final cents = money == null || !_hasDigit(money[2]!)
          ? null
          : parseMoneyCents(money[2]!);
      if (cents == null) {
        unread.add(row);
        warnings.add('Um desconto não foi lido por inteiro.');
      } else if (items.isNotEmpty &&
          (items.last.totalCents == null || cents <= items.last.totalCents!)) {
        items.add(items.removeLast()._discounted(cents));
        itemDiscounts += cents;
      } else {
        itemDiscounts += cents;
      }
      continue;
    }
    if (sale == null) {
      final label = _splitLabel(row);
      // A lone value may be the total of the item right above it.
      if (!label.hasLetters && pending.isEmpty) {
        unread.add(row);
        continue;
      }
      if (label.startsItem && pending.isNotEmpty) flushPending();
      pending.add(i);
      continue;
    }

    final own = _splitLabel(sale.prefix);
    if (pending.isEmpty) {
      emit(sale, [i], sale.prefix);
    } else if (own.startsItem && own.hasLetters) {
      flushPending();
      emit(sale, [i], sale.prefix);
    } else {
      // Two-row layout, or a description that wrapped to the next row.
      var text = pendingText();
      int? labelTotal;
      final m = _trailingMoney.firstMatch(text);
      if (sale.totalCents == null && m != null && _hasDigit(m[2]!)) {
        labelTotal = parseMoneyCents(m[2]!);
        text = text.substring(0, m.start);
      }
      emit(sale, [...pending, i], '$text ${sale.prefix}'.trim(),
          totalFromLabel: labelTotal);
      pending.clear();
    }
  }
  flushPending();

  // Footer.
  int? gross, due, footerDiscount, subtotal, paid, paidTotal, change, count;
  var surcharge = 0;
  int? moneyAt(int i) {
    final here = _lastMoney(rows[i].text);
    if (here != null || i + 1 >= rows.length) return here;
    // Value alone on the next row belongs to this label.
    return RegExp(r'[A-Za-z]{2}').hasMatch(fixDigits(rows[i + 1].text)
            .replaceAll(RegExp(r'R\$'), ''))
        ? null
        : _lastMoney(rows[i + 1].text);
  }

  for (var i = end; i < rows.length; i++) {
    final w = words[i];
    if (sales[i] != null && !_payment.hasMatch(w)) {
      warnings.add(wrongOrder);
      continue;
    }
    if (_itemCount.hasMatch(w)) {
      final n = RegExp(r'(\d{1,4})\s*$').firstMatch(rows[i].text)?[1];
      count ??= n == null ? null : int.parse(n);
      if (n == null && i + 1 < rows.length) {
        final next = RegExp(r'^\d{1,4}$').firstMatch(rows[i + 1].text);
        count ??= next == null ? null : int.parse(next[0]!);
      }
    } else if (_taxInfo.hasMatch(w)) {
      continue;
    } else if (_due.hasMatch(w)) {
      due ??= moneyAt(i);
    } else if (_paid.hasMatch(w)) {
      paidTotal ??= moneyAt(i);
    } else if (_paymentHeader.hasMatch(w)) {
      continue;
    } else if (_subtotal.hasMatch(w)) {
      subtotal ??= moneyAt(i);
    } else if (_discount.hasMatch(w)) {
      footerDiscount ??= moneyAt(i);
    } else if (_surcharge.hasMatch(w)) {
      surcharge = moneyAt(i) ?? surcharge;
    } else if (_change.hasMatch(w)) {
      change ??= moneyAt(i);
    } else if (_payment.hasMatch(w)) {
      final v = moneyAt(i);
      if (v != null) paid = (paid ?? 0) + v;
    } else if (_gross.hasMatch(w)) {
      gross ??= moneyAt(i);
    }
  }
  paid ??= paidTotal;

  final discount = footerDiscount ?? itemDiscounts;
  final sum = items.fold(0, (s, i) => s + (i.totalCents ?? 0));
  var total = due;
  if (total == null && gross != null) {
    // "Valor total" is printed before discounts in some layouts and after in
    // others. Only the value consistent with what was read is accepted.
    final net = gross - discount + surcharge;
    final settled = paid == null ? null : paid - (change ?? 0);
    if (net == gross || settled == gross) {
      total = gross;
    } else if (settled == net) {
      total = net;
    } else if (sum - discount + surcharge == gross) {
      total = gross;
    } else {
      total = net;
      if (sum != gross) {
        warnings.add('Não deu para saber se o total já inclui os descontos. '
            'Confira o total da compra.');
      }
    }
  }

  // Header and identification.
  final headEnd = headerRow ?? start;
  String? market, cnpj;
  for (var i = 0; i < headEnd && i < rows.length; i++) {
    if (words[i].contains('CONSUMIDOR')) continue;
    final compact = fixDigits(rows[i].text).replaceAll(RegExp(r'[.\s/\-]'), '');
    final m = RegExp(r'\d{14}').firstMatch(compact);
    if (cnpj == null && m != null && isValidCnpj(m[0]!)) cnpj = m[0];
    if (market == null) {
      final name = rows[i].text
          .replaceAll(
              RegExp(r'C\.?\s?N\.?\s?P\.?\s?J\.?\s*:?\s*[\dOIlSB./\-\s]{14,}',
                  caseSensitive: false),
              '')
          .trim();
      final noise = RegExp(r'\bCNPJ\b|DANFE|DOCUMENTO|AUXILIAR|NFC\W?E|NOTA\W'
          r'|CUPOM|\bIE\b|INSCR|^\W*(?:RUA|R|AV|AVENIDA|ROD|RODOVIA)\b'
          r'|\bCEP\b|FONE|\bTEL|CURITIBA|CONSUMIDOR|CPF|EMISSAO');
      if (!noise.hasMatch(_words(name)) &&
          RegExp('[A-Za-zÀ-ú]').allMatches(name).length >= 4) {
        market = name.replaceAll(RegExp(r'^[\W\d]+|[\s\-,;:]+$'), '');
      }
    }
  }
  final (key, brokenKey) = _findKey(rows);
  if (key != null && cnpj == null) {
    final fromKey = key.substring(6, 20);
    if (isValidCnpj(fromKey)) cnpj = fromKey;
  }
  final date = _findDate(rows, words);

  // Checks.
  final seqs = [for (final i in items) if (i.sequence != null) i.sequence!];
  if (seqs.length >= 2 && seqs.length * 2 >= items.length) {
    final missing = [
      for (var n = seqs.first; n < seqs.last; n++)
        if (!seqs.contains(n)) n,
    ];
    if (missing.isNotEmpty && missing.length <= 10) {
      warnings.add('Parece faltar o item ${missing.join(', ')} do cupom.');
    }
  }
  if (count != null && count != items.length) {
    warnings.add('O cupom diz $count itens e foram lidos ${items.length}.');
  }
  if (items.isEmpty) warnings.add('Nenhum item foi lido nesta foto.');
  if (total == null) {
    warnings.add('O total do cupom não foi lido.');
  } else if (sum - discount + surcharge != total) {
    warnings.add('A soma dos itens não bate com o total do cupom.');
  }
  if (footerDiscount != null &&
      itemDiscounts > 0 &&
      itemDiscounts != footerDiscount) {
    warnings.add('Os descontos dos itens não batem com o desconto total.');
  }
  if (subtotal != null && subtotal != sum && subtotal != sum - itemDiscounts) {
    warnings.add('A soma dos itens não bate com o subtotal do cupom.');
  }
  if (key == null && brokenKey) {
    warnings.add('A chave do cupom foi lida com erro. Leia o QR Code para '
        'evitar importar a mesma nota duas vezes.');
  }
  if (key != null &&
      date != null &&
      (date.year % 100 != int.parse(key.substring(2, 4)) ||
          date.month != int.parse(key.substring(4, 6)))) {
    warnings.add('A data lida não combina com a chave do cupom.');
  }

  return ParsedReceipt(
    items: items,
    discountCents: discount,
    surchargeCents: surcharge,
    totalCents: total,
    paidCents: paid,
    changeCents: change,
    market: market,
    cnpj: cnpj,
    date: date,
    accessKey: key,
    warnings: warnings.toSet().toList(),
    unreadRows: unread,
  );
}

/// The key is printed in 11 groups of 4, often split in two or three rows.
(String?, bool) _findKey(List<ReceiptRow> rows) {
  var broken = false;
  for (var span = 1; span <= 3; span++) {
    for (var i = 0; i + span <= rows.length; i++) {
      final text = [for (var k = i; k < i + span; k++) rows[k].text].join(' ');
      for (final m
          in RegExp('$_d(?:[ .]?$_d){42,}').allMatches(text)) {
        final raw = m[0]!.replaceAll(RegExp('[ .]'), '');
        if (RegExp(r'\d').allMatches(raw).length < raw.length * 0.8) continue;
        final digits = fixDigits(raw);
        for (var s = 0; s + 44 <= digits.length; s++) {
          final key = digits.substring(s, s + 44);
          if (isValidAccessKey(key)) return (key, false);
        }
        broken = true;
      }
    }
  }
  return (null, broken);
}

DateTime? _findDate(List<ReceiptRow> rows, List<String> words) {
  final pattern = RegExp('(?<![0-9])($_d{2})[/.\\-]($_d{2})[/.\\-]'
      '($_d{4}|$_d{2})(?![0-9])'
      '(?:\\D{1,12}?($_d{2}):($_d{2})(?::($_d{2}))?)?');
  DateTime? first;
  for (var i = 0; i < rows.length; i++) {
    for (final m in pattern.allMatches(rows[i].text)) {
      int at(int g) => int.tryParse(fixDigits(m[g] ?? '')) ?? 0;
      final year = at(3) < 100 ? 2000 + at(3) : at(3);
      if (year < 2010 || year > 2100 || at(4) > 23 || at(5) > 59) continue;
      final d = DateTime(year, at(2), at(1), at(4), at(5), at(6));
      if (d.month != at(2) || d.day != at(1)) continue;
      if (words[i].contains('EMISS')) return d;
      first ??= d;
    }
  }
  return first;
}
