/// Compares a receipt with the purchase the couple closed from the list, so
/// that the same shopping is not counted twice. Pure Dart.
library;

import '../../core/format.dart';
import '../../core/brands.dart';
import '../../core/models.dart';
import 'receipt_draft.dart';
import 'receipt_matcher.dart';

int _dayNumber(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;

/// Purchases closed from the list up to one day away from the receipt, most
/// likely first. The day after counts too: the list may be closed at home,
/// past midnight.
List<Purchase> replaceableBy(
  List<Purchase> purchases, {
  required DateTime at,
  required String market,
  required int? totalCents,
}) {
  final near = [
    for (final p in purchases)
      if (p.source == PurchaseSource.list &&
          (_dayNumber(p.at) - _dayNumber(at)).abs() <= 1)
        p,
  ];
  int cost(Purchase p) =>
      (totalCents != null && _totalClose(p, totalCents) ? 0 : 4) +
      (sameMarket(p.market, market) ? 0 : 2) +
      (_dayNumber(p.at) == _dayNumber(at) ? 0 : 1);
  int distance(Purchase p) => (p.totalCents - (totalCents ?? 0)).abs();
  return near
    ..sort((a, b) {
      final c = cost(a).compareTo(cost(b));
      return c != 0 ? c : distance(a).compareTo(distance(b));
    });
}

/// Within 5%: prices typed in the aisle rarely match to the cent.
bool _totalClose(Purchase p, int totalCents) =>
    totalCents > 0 && (p.totalCents - totalCents).abs() * 20 <= totalCents;

const _marketNoise = {
  'supermercado', 'supermercados', 'mercado', 'hipermercado', 'super', //
  'comercio', 'alimentos', 'ltda', 'sa', 'eireli', 'me', 'epp', 'cia', //
  'companhia', 'de', 'do', 'da', 'e', 'nao', 'informado', 'atacado',
  'atacadista', 'distribuidora', 'loja', 'filial', 'curitiba',
};

bool sameMarket(String a, String b) {
  Set<String> words(String s) => normalizeName(s)
      .split(RegExp('[^a-z0-9]+'))
      .where((w) => w.length >= 3 && !_marketNoise.contains(w))
      .toSet();
  return words(a).intersection(words(b)).isNotEmpty;
}

/// The purchase that is evidently the same shopping, to be pre-selected; null
/// when the user should decide with no hint. [likely] comes sorted.
Purchase? evidentReplacement(
  List<Purchase> likely, {
  required String market,
  required int? totalCents,
  required List<DraftItem> items,
}) {
  bool evident(Purchase p) {
    if (totalCents != null && _totalClose(p, totalCents)) return true;
    // Prices are optional in the list, so its total may be incomplete: what
    // was ticked also tells.
    if (p.items.length < 3) return false;
    final found = p.items
        .where((i) => items.any((d) => matchScore(d.name, i.name) >= .7))
        .length;
    return found * 10 >= p.items.length * 6;
  }

  final matches = likely.where(evident).toList();
  if (matches.length == 1) return matches.single;
  // Two candidates: only the market can settle it.
  final here = matches.where((p) => sameMarket(p.market, market)).toList();
  return here.length == 1 ? here.single : null;
}

/// The same product in both, with a different quantity or price.
class ItemDifference {
  const ItemDifference(this.marked, this.receiptQty, this.receiptCents);
  final PurchaseItem marked;

  /// In the unit of [marked]; null when units cannot be compared.
  final double? receiptQty;
  final int? receiptCents;
}

class Reconciliation {
  const Reconciliation(this.onlyOnReceipt, this.onlyMarked, this.different);
  final List<DraftItem> onlyOnReceipt;

  /// Ticked in the list but absent from the receipt.
  final List<PurchaseItem> onlyMarked;
  final List<ItemDifference> different;
  bool get isEmpty =>
      onlyOnReceipt.isEmpty && onlyMarked.isEmpty && different.isEmpty;
}

Reconciliation reconcile(Purchase marked, List<DraftItem> receipt) {
  final used = <DraftItem>{};
  final onlyMarked = <PurchaseItem>[];
  final different = <ItemDifference>[];
  final seen = <String>{};

  for (var i = 0; i < marked.items.length; i++) {
    final id = marked.items[i].pantryItemId;
    if (id != null && !seen.add(id)) continue;
    // Lines of the same pantry item are one product, as in the stock.
    final indexes = [
      for (var j = i; j < marked.items.length; j++)
        if (j == i || (id != null && marked.items[j].pantryItemId == id)) j,
    ];
    final lines = [for (final j in indexes) marked.items[j]];
    final first = lines.first;
    final item = lines.length == 1
        ? first
        : PurchaseItem(
            name: first.name,
            unit: first.unit,
            category: first.category,
            pantryItemId: id,
            brand: joinBrands([for (final l in lines) ...brandsOf(l.brand)]),
            qty: lines.fold(0.0, (s, l) => s + l.qty),
            totalCents: lines.any((l) => l.totalCents == null)
                ? null
                : lines.fold<int>(0, (s, l) => s + l.totalCents!),
          );
    final found = [
      for (final d in receipt)
        if (id != null && d.link == PantryLink.existing && d.pantryItemId == id
            // Not linked to another pantry item: the ticked line decides.
            ||
            d.link != PantryLink.existing && indexes.contains(d.boughtIndex))
          d,
    ];
    if (found.isEmpty) {
      onlyMarked.add(item);
      continue;
    }
    used.addAll(found);

    double? qty = 0;
    int? cents = 0;
    for (final d in found) {
      final entry = d.stockIn(item.unit).qty;
      qty = qty == null || entry == null ? null : qty + entry;
      cents = cents == null || d.paidCents == null
          ? null
          : cents + d.paidCents!;
    }
    final qtyDiffers = qty != null && (qty - item.qty).abs() > .0005;
    final priceDiffers =
        cents != null && item.totalCents != null && cents != item.totalCents;
    if (qtyDiffers || priceDiffers) {
      different.add(ItemDifference(item, qty, cents));
    }
  }
  return Reconciliation(
    [for (final d in receipt) if (!used.contains(d)) d],
    onlyMarked,
    different,
  );
}

/// Ticked in the list but on no receipt line. Used when the shopping was not
/// closed yet: otherwise they would stay in the cart for the next one.
List<ListItem> tickedOffReceipt(List<ListItem> list, List<DraftItem> receipt) {
  final billed = {for (final d in receipt) d.listItemId};
  return [
    for (final l in list)
      if (l.checked && !billed.contains(l.id)) l,
  ];
}
