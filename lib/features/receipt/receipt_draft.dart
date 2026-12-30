/// Editable state of the review and its conversion into a [Purchase].
/// Pure Dart.
library;

import '../../core/format.dart';
import '../../core/brands.dart';
import '../../core/models.dart';
import 'receipt_matcher.dart';
import 'receipt_parser.dart';
import 'receipt_stock.dart';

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
  })  : description = name,
        issues = {...issues};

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

  /// As read: keeps the package size when the user shortens the name.
  final String description;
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

  /// How much enters the pantry, typed by the user, in [_typedStockUnit].
  double? _typedStock;
  String? _typedStockUnit;

  void setStock(double qty, String pantryUnit) {
    _typedStock = qty;
    _typedStockUnit = pantryUnit;
  }

  /// After a change that makes the typed amount stale.
  void clearStock() => _typedStock = _typedStockUnit = null;

  /// What this line adds to a stock counted in [pantryUnit].
  StockEntry stockIn(String pantryUnit) {
    if (_typedStock != null && _typedStockUnit == pantryUnit) {
      return StockEntry(_typedStock,
          math: 'Entram ${formatQty(_typedStock!, pantryUnit)}');
    }
    if (qty == null) return const StockEntry(null);
    return stockEntry(
      qty: qty!,
      unit: unit,
      pantryUnit: pantryUnit,
      pack: receiptPackOf(name) ?? receiptPackOf(description),
    );
  }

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
    clearStock();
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
  /// How much enters the pantry is never accepted here, only answered.
  void accept() {
    issues = {
      if (name.trim().isEmpty) ItemIssue.missingName,
      if (qty == null) ItemIssue.missingQty,
    };
  }

  bool get canAccept => name.trim().isNotEmpty && qty != null;
}

String _newNameOf(DraftItem d) => d.newPantryName.trim().isEmpty
    ? readableName(d.name)
    : d.newPantryName.trim();

/// Unit of the pantry item [d] goes to; null when it goes nowhere. Lines that
/// create the same new product follow the first one.
String? pantryUnitFor(
        DraftItem d, List<DraftItem> items, List<PantryItem> pantry) =>
    switch (d.link) {
      PantryLink.none => null,
      PantryLink.existing =>
        pantry.where((p) => p.id == d.pantryItemId).firstOrNull?.unit,
      PantryLink.create => items
          .firstWhere(
            (o) =>
                o.link == PantryLink.create &&
                normalizeName(_newNameOf(o)) == normalizeName(_newNameOf(d)),
            orElse: () => d,
          )
          .unit,
    };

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
/// A line whose amount in the pantry's unit is unknown is saved without link,
/// as when closing from the list; the screen asks before it gets here.
///
/// [replaces] is the purchase closed from the list for the same shopping.
/// [unbilled] items were ticked but are not on the receipt: they are saved with
/// no price, entering the stock without adding to the spending.
/// [unbilledListIds] leave the list together with them.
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
  List<PurchaseItem> unbilled = const [],
  List<String> unbilledListIds = const [],
}) {
  final pantryById = {for (final p in pantry) p.id: p};
  final listById = {for (final l in list) l.id: l};
  final created = <String, PantryItem>{};
  final purchaseItems = <PurchaseItem>[];

  for (final d in items) {
    final listed = listById[d.listItemId];
    final ticked = d.boughtIndex == null
        ? null
        : replaces?.items.elementAtOrNull(d.boughtIndex!);
    PantryItem? target;
    if (d.link == PantryLink.existing) {
      target = pantryById[d.pantryItemId];
    } else if (d.link == PantryLink.create && addToPantry) {
      // Two lines of the same new product share one pantry item.
      final name = _newNameOf(d);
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
    final stock =
        !addToPantry || target == null ? null : d.stockIn(target.unit).qty;
    purchaseItems.add(PurchaseItem(
      name: d.name.trim(),
      qty: stock ?? d.qty!,
      unit: stock == null ? d.unit : target!.unit,
      category: target?.category ?? listed?.category ?? 'outros',
      totalCents: d.paidCents,
      pantryItemId: stock == null ? null : target!.id,
      brand: listed != null
          ? brandToBuy(listed, target)
          : ticked?.brand ??
                brandIn('${d.name} ${d.rawText}', [
                  ...brandsOf(target?.preferredBrand),
                  ...brandsOf(target?.brand),
                ]),
    ));
  }

  for (final k in unbilled) {
    purchaseItems.add(PurchaseItem(
      name: k.name,
      qty: k.qty,
      unit: k.unit,
      category: k.category,
      pantryItemId: addToPantry ? k.pantryItemId : null,
      brand: k.brand,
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
      ...unbilledListIds,
    }.toList(),
    replaces,
  );
}
