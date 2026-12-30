import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/brands.dart';
import '../../core/catalog.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../data/providers.dart';
import 'purchase_id.dart';
import 'quick_add_parser.dart';
import 'units.dart';

/// One row of the screen. Compares by value: the list is only rebuilt when
/// rows appear, leave or move; a changed item rebuilds its own row alone.
sealed class ListRow {
  const ListRow(this.key);
  final String key;
}

class HeaderRow extends ListRow {
  const HeaderRow(this.category, this.count) : super('h:$category');

  /// Null for "No carrinho".
  final String? category;
  final int count;

  @override
  bool operator ==(Object other) =>
      other is HeaderRow && other.category == category && other.count == count;
  @override
  int get hashCode => Object.hash(category, count);
}

class ItemRow extends ListRow {
  const ItemRow(this.id) : super('i:$id');
  final String id;

  @override
  bool operator ==(Object other) => other is ItemRow && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

@immutable
class ListLayout {
  ListLayout(this.rows)
    : positions = {for (final (i, r) in rows.indexed) r.key: i};

  /// To buy, by aisle; then what is already in the cart. Items in [lingering]
  /// were just checked and stay put for a moment, so the row does not run away
  /// from the finger.
  factory ListLayout.of(
    List<ListItem> items, {
    Set<String> lingering = const {},
  }) {
    final order = categories.keys.toList();
    final groups = <String, List<ListItem>>{};
    final cart = <ListItem>[];
    for (final i in items) {
      if (i.checked && !lingering.contains(i.id)) {
        cart.add(i);
      } else {
        final c = categories.containsKey(i.category) ? i.category : 'outros';
        groups.putIfAbsent(c, () => []).add(i);
      }
    }
    return ListLayout([
      for (final c in order)
        if (groups[c] case final group?) ...[
          HeaderRow(c, group.length),
          for (final i in group) ItemRow(i.id),
        ],
      if (cart.isNotEmpty) HeaderRow(null, cart.length),
      for (final i in cart) ItemRow(i.id),
    ]);
  }

  final List<ListRow> rows;
  final Map<String, int> positions;

  @override
  bool operator ==(Object other) =>
      other is ListLayout && listEquals(other.rows, rows);
  @override
  int get hashCode => Object.hashAll(rows);
}

final itemsByIdProvider = Provider<Map<String, ListItem>>(
  (ref) => {
    for (final i in ref.watch(listProvider).value ?? const <ListItem>[])
      i.id: i,
  },
);

/// Everything a row shows, comparable by value (ListItem has no ==).
String rowSignature(ListItem? i) => i == null ? '' : jsonEncode(i.toMap());

/// Running numbers of the shopping trip.
typedef CartTotals = ({int cents, int checked, int count, int unpriced});

CartTotals cartTotals(Iterable<ListItem> items) {
  var cents = 0, checked = 0, count = 0, unpriced = 0;
  for (final i in items) {
    count++;
    if (!i.checked) continue;
    checked++;
    if (i.paidCents == null) {
      unpriced++;
    } else {
      cents += i.paidCents!;
    }
  }
  return (cents: cents, checked: checked, count: count, unpriced: unpriced);
}

final cartTotalsProvider = Provider<CartTotals>(
  (ref) => cartTotals(ref.watch(listProvider).value ?? const []),
);

/// What is going to be saved when the trip is closed.
class Closing {
  Closing(this.items, List<PantryItem>? pantry)
    : _pantry = pantry == null ? null : {for (final p in pantry) p.id: p},
      _byName = {
        for (final p in pantry ?? const <PantryItem>[]) nameKey(p.name): p,
      };

  /// Checked list items.
  final List<ListItem> items;

  /// Null while the pantry has not loaded: links are then trusted as they are.
  final Map<String, PantryItem>? _pantry;
  final Map<String, PantryItem> _byName;

  PantryItem? pantryOf(ListItem i) =>
      _pantry?[i.pantryItemId] ?? _byName[nameKey(i.name)];

  /// Not in the pantry: the person chooses whether to create them.
  late final List<ListItem> unlinked = _pantry == null
      ? const []
      : [
          for (final i in items)
            if (pantryOf(i) == null) i,
        ];

  /// In the pantry, but bought in a measure that cannot be converted.
  late final List<ListItem> otherMeasure = [
    for (final i in items)
      if (pantryOf(i) case final p? when stockQty(i, p.unit) == null) i,
  ];

  ({Purchase purchase, List<String> listItemIds, List<PantryItem> created})
  build({
    required String market,
    required int totalCents,
    required String byName,
    required DateTime at,
    required Set<String> createInPantry,

    /// Answers for [otherMeasure]: list item id -> amount in the pantry unit.
    Map<String, double> stockAnswers = const {},
  }) {
    final created = <PantryItem>[];
    final lines = <PurchaseItem>[];
    for (final i in items) {
      final p = pantryOf(i);
      var qty = i.qty;
      var unit = i.unit;
      String? link;
      if (p != null) {
        final stock = stockQty(i, p.unit) ?? stockAnswers[i.id];
        if (stock != null) {
          link = p.id;
          qty = stock;
          unit = p.unit;
        }
      } else if (_pantry == null) {
        link = i.pantryItemId;
      } else if (createInPantry.contains(i.id)) {
        link = pantryIdFor(i.id);
        created.add(
          PantryItem(
            id: link,
            name: i.name,
            category: i.category,
            unit: i.unit,
            // Stock comes from the purchase line itself.
            targetQty: i.qty,
            minQty: i.unit == 'un' && i.qty > 1 ? 1 : 0,
            emoji: i.emoji,
            imageUrl: i.imageUrl,
          ),
        );
      }
      lines.add(
        PurchaseItem(
          name: i.name,
          qty: qty,
          unit: unit,
          category: i.category,
          totalCents: i.paidCents,
          pantryItemId: link,
          brand: brandToBuy(i, p),
        ),
      );
    }
    final ids = [for (final i in items) i.id];
    return (
      purchase: Purchase(
        id: purchaseIdFor(ids),
        market: market,
        at: at,
        items: lines,
        totalCents: totalCents,
        source: PurchaseSource.list,
        byName: byName,
      ),
      listItemIds: ids,
      created: created,
    );
  }
}

/// "Da última vez: R$ 4,59 / kg no Condor (12/11)". Null without history.
String? lastPriceHint(ListItem item, List<Purchase> purchases) {
  final key = nameKey(item.name);
  for (final p in purchases) {
    for (final line in p.items) {
      final same = item.pantryItemId != null && line.pantryItemId != null
          ? line.pantryItemId == item.pantryItemId
          : nameKey(line.name) == key;
      final cents = line.unitCents;
      if (!same || cents == null) continue;
      final day = '${p.at.day}/${p.at.month}'.replaceAllMapped(
        RegExp(r'\b\d\b'),
        (m) => '0${m[0]}',
      );
      return 'Da última vez: ${formatCents(cents)} por ${line.unit}'
          '${p.market.isEmpty ? '' : ' (${p.market}, $day)'}';
    }
  }
  return null;
}

final marketsProvider = FutureProvider<List<String>>((ref) async {
  final json = await rootBundle.loadString('assets/data/mercados.json');
  return [for (final m in jsonDecode(json) as List) m['nome'] as String];
});

String listAsText(
  List<ListItem> items, {
  Map<String, PantryItem> pantry = const {},
}) {
  final layout = ListLayout.of(items.where((i) => !i.checked).toList());
  final byId = {for (final i in items) i.id: i};
  final out = StringBuffer('Lista de compras');
  for (final r in layout.rows) {
    switch (r) {
      case HeaderRow(:final category):
        out.write('\n\n${categories[category]}');
      case ItemRow(:final id):
        final i = byId[id]!;
        final brand = brandToBuy(i, pantry[i.pantryItemId]);
        out.write(
          '\n- ${i.name}${brand == null ? '' : ' ($brand)'}: '
          '${formatQty(i.qty, i.unit)}',
        );
    }
  }
  return out.toString();
}

String itemsLabel(int n) => n == 1 ? '1 item' : '$n itens';
