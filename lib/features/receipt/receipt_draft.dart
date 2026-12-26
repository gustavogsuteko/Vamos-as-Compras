/// Editable state of the review and its conversion into a [Purchase].
/// Pure Dart.
library;

import '../../core/format.dart';
import '../../core/models.dart';
import 'receipt_matcher.dart';
import 'receipt_parser.dart';

const receiptUnits = ['un', 'kg', 'g', 'L', 'ml', 'pct', 'cx', 'dz'];

/// Reads what a person types: "12,90", "12.9", "12", "1.234,56". In 1/10000.
int? parseTypedMoneyE4(String text) {
  var t = text.replaceAll(RegExp(r'[R$\s]'), '');
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
    t = t.replaceAll('.', '');
  }
  final m = RegExp(r'^(\d{1,7})(?:\.(\d{0,4}))?$').firstMatch(t);
  if (m == null) return null;
  return int.parse(m[1]!) * 10000 + int.parse((m[2] ?? '').padRight(4, '0'));
}

int? parseTypedCents(String text) {
  final v = parseTypedMoneyE4(text);
  return v == null || v % 100 != 0 ? null : v ~/ 100;
}

String centsToText(int? cents) => cents == null
    ? ''
    : '${cents ~/ 100},${'${cents % 100}'.padLeft(2, '0')}';

String e4ToText(int? e4) {
  if (e4 == null) return '';
  final decimals = '${e4 % 10000}'.padLeft(4, '0');
  final short = decimals.replaceFirst(RegExp(r'0{1,2}$'), '');
  return '${e4 ~/ 10000},$short';
}

/// closePurchase writes one atomic batch, which limits distinct products.
const maxStockProducts = 249;

/// Where the item goes besides the history.
enum PantryLink { none, existing, create }

class DraftItem {
  DraftItem({
    required this.id,
    this.name = '',
    this.rawText = '',
    this.qty,
    this.unit = 'un',
    this.unitPriceE4,
    this.totalCents,
    this.discountCents = 0,
    Set<ItemIssue> issues = const {},
  }) : issues = {...issues};

  factory DraftItem.fromParsed(int id, ParsedItem p) => DraftItem(
        id: id,
        name: p.description,
        rawText: p.rawText,
        qty: p.qty,
        unit: p.unit ?? 'un',
        unitPriceE4: p.unitPriceE4,
        totalCents: p.totalCents,
        discountCents: p.discountCents,
        issues: p.issues,
      );

  final int id;
  String name;
  final String rawText;
  double? qty;
  String unit;
  int? unitPriceE4, totalCents;
  int discountCents;
  Set<ItemIssue> issues;

  PantryLink link = PantryLink.none;
  String? pantryItemId, listItemId;

  /// Name of the pantry item to create.
  String newPantryName = '';
  bool unitAccepted = false;

  /// Position in the purchase being replaced, see [MatchCandidate.boughtIndex].
  int? boughtIndex;

  /// The user chose the link: automatic matching must not touch it.
  bool linkChosen = false;

  int? get paidCents => totalCents == null ? null : totalCents! - discountCents;

  void applyMatch(MatchCandidate? m) {
    pantryItemId = m?.pantryItemId;
    listItemId = m?.listItemId;
    boughtIndex = m?.boughtIndex;
    link = pantryItemId != null ? PantryLink.existing : PantryLink.none;
    unitAccepted = false;
  }

  /// After an edit: what the user typed is checked, not doubted.
  void recheck() {
    issues = {
      if (name.trim().isEmpty) ItemIssue.missingName,
      if (qty == null) ItemIssue.missingQty,
      if (totalCents == null) ItemIssue.missingTotal,
      if (qty != null &&
          unitPriceE4 != null &&
          totalCents != null &&
          !lineMathMatches(qty!, unitPriceE4!, totalCents!))
        ItemIssue.mathMismatch,
    };
  }

  /// "Está certo": accepts every doubt that is not a missing required field.
  void accept() {
    issues = {
      if (name.trim().isEmpty) ItemIssue.missingName,
      if (qty == null) ItemIssue.missingQty,
    };
    unitAccepted = true;
  }

  bool get canAccept => name.trim().isNotEmpty && qty != null;
}

enum _Kind { weight, volume, count, dozen }

_Kind _kind(String unit) => switch (unit) {
      'kg' || 'g' => _Kind.weight,
      'L' || 'ml' => _Kind.volume,
      'dz' => _Kind.dozen,
      _ => _Kind.count,
    };

/// True when adding the receipt's quantity to the pantry would mix, say,
/// kilos with units.
bool unitsConflict(String receiptUnit, String pantryUnit) =>
    _kind(receiptUnit) != _kind(pantryUnit);

/// Exact conversion between kg/g and L/ml; otherwise the quantity as it is.
(double, String) toPantryUnit(double qty, String unit, String? pantryUnit) {
  if (pantryUnit == null || pantryUnit == unit) return (qty, unit);
  double round(double v) => (v * 1000).roundToDouble() / 1000;
  return switch ((unit, pantryUnit)) {
    ('kg', 'g') || ('L', 'ml') => (round(qty * 1000), pantryUnit),
    ('g', 'kg') || ('ml', 'L') => (round(qty / 1000), pantryUnit),
    _ => (qty, unit),
  };
}

class ReceiptSave {
  const ReceiptSave(this.purchase, this.newPantryItems, this.listItemIds,
      [this.replaces]);
  final Purchase purchase;
  final List<PantryItem> newPantryItems;
  final List<String> listItemIds;
  final Purchase? replaces;

  int get stockProducts => {
        for (final i in [...purchase.items, ...?replaces?.items])
          if (i.pantryItemId != null) i.pantryItemId,
      }.length;
}

/// Same receipt, same id on any phone: saving twice does not duplicate.
String receiptPurchaseId(String? accessKey, String fallback) =>
    accessKey ?? fallback;

/// Every item must have a name and a quantity. With [addToPantry] false the
/// items are saved without `pantryItemId`, so the stock does not change.
///
/// [replaces] is the purchase closed from the list for the same shopping. Its
/// [kept] items, absent from the receipt, are carried over with no price, so
/// that they stay in stock without adding to the spending.
ReceiptSave buildReceiptSave({
  required String fallbackId,
  required String? accessKey,
  required String market,
  required DateTime at,
  required int totalCents,
  required String byName,
  required List<DraftItem> items,
  required bool addToPantry,
  required List<PantryItem> pantry,
  required List<ListItem> list,
  required String Function() newId,
  ({String category, String? emoji}) Function(String name)? classify,
  Purchase? replaces,
  List<PurchaseItem> kept = const [],
}) {
  final pantryById = {for (final p in pantry) p.id: p};
  final listById = {for (final l in list) l.id: l};
  final created = <String, PantryItem>{};
  final purchaseItems = <PurchaseItem>[];

  for (final d in items) {
    final listed = listById[d.listItemId];
    PantryItem? target;
    if (d.link == PantryLink.existing) {
      target = pantryById[d.pantryItemId];
    } else if (d.link == PantryLink.create && addToPantry) {
      // Two lines of the same new product share one pantry item.
      final name = d.newPantryName.trim().isEmpty
          ? readableName(d.name)
          : d.newPantryName.trim();
      final kind = classify?.call(name);
      target = created.putIfAbsent(
        normalizeName(name),
        () => PantryItem(
          id: newId(),
          name: name,
          category: listed?.category ?? kind?.category ?? 'outros',
          emoji: listed?.emoji ?? kind?.emoji,
          unit: d.unit,
          // closePurchase adds what was bought on top of this.
          qty: 0,
        ),
      );
    }
    final (qty, unit) = toPantryUnit(d.qty!, d.unit, target?.unit);
    purchaseItems.add(PurchaseItem(
      name: d.name.trim(),
      qty: qty,
      unit: unit,
      category: target?.category ?? listed?.category ?? 'outros',
      totalCents: d.paidCents,
      pantryItemId: addToPantry ? target?.id : null,
    ));
  }

  for (final k in replaces == null ? const <PurchaseItem>[] : kept) {
    purchaseItems.add(PurchaseItem(
      name: k.name,
      qty: k.qty,
      unit: k.unit,
      category: k.category,
      pantryItemId: k.pantryItemId,
    ));
  }

  return ReceiptSave(
    Purchase(
      id: receiptPurchaseId(accessKey, fallbackId),
      market: market.trim(),
      at: at,
      items: purchaseItems,
      totalCents: totalCents,
      source: PurchaseSource.receipt,
      byName: byName,
      receiptKey: accessKey,
      replacesId: replaces?.id,
    ),
    created.values.toList(),
    {
      for (final d in items)
        if (listById.containsKey(d.listItemId)) d.listItemId!,
    }.toList(),
    replaces,
  );
}
