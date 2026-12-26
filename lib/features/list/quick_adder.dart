import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/catalog.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/planner.dart' show quickStep;
import '../../data/providers.dart';
import 'product_index.dart';
import 'quick_add_parser.dart';
import 'units.dart';

/// What one line of the list will look like, before it has an id.
typedef Draft = ({
  String name,
  double qty,
  String unit,
  String category,
  String? emoji,
  String? imageUrl,
  String? pantryItemId,

  /// The unit was typed, so it cannot be reinterpreted when adding up.
  bool unitTyped,
});

/// Sold by weight: "tomate 500g" is a quantity. Elsewhere it is a package.
const _bulk = {'hortifruti', 'carnes', 'frios', 'padaria'};

String _capitalized(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Turns a typed entry into a list line, using [index] for aisle, unit and
/// pantry link.
Draft draftFor(ParsedEntry e, ProductIndex index) {
  final known = index.find(e);
  final like = known ?? index.guess(e.name);
  final target = known?.unit;
  final category = like?.category ?? 'outros';
  var qty = e.qty;
  String unit;
  var name = e.label;
  var plainName = e.packSize == null;

  if (e.unit != null) {
    unit = e.unit!;
    final dozens = target == 'dz' ? convertQty(qty, unit, 'dz') : null;
    if (dozens != null && dozens % 1 == 0) {
      qty = dozens;
      unit = 'dz';
    }
  } else if (e.packSize != null) {
    final soldByWeight =
        (target == 'kg' || target == 'g') && _bulk.contains(category);
    if (soldByWeight && !e.hasQty) {
      qty = e.packSize!;
      unit = e.packUnit!;
      name = e.name;
      plainName = true;
    } else {
      unit = const {'un', 'pct', 'cx'}.contains(target) ? target! : 'un';
    }
  } else if (target == null || target == 'g' || target == 'ml') {
    unit = 'un'; // A bare "presunto" is not 1 g.
  } else if (target == 'dz' && qty >= 6) {
    unit = 'un'; // "12 ovos" are eggs, not dozens.
  } else {
    unit = target;
  }

  return (
    // Same product, other spelling ("leites"): use the known name.
    name: plainName && known != null && nameKey(name) == known.key
        ? known.name
        : _capitalized(name),
    qty: qty,
    unit: unit,
    category: category,
    emoji: like?.emoji,
    imageUrl: known?.imageUrl,
    pantryItemId: known?.pantryItemId,
    unitTyped: e.unit != null,
  );
}

/// Result of one addition, enough to describe it and to undo it.
class AddResult {
  AddResult(this.added, this.merged);

  final List<ListItem> added;

  /// Lines that already existed: [before] plus [delta] became [after].
  final List<({ListItem before, ListItem after, double delta})> merged;

  int get count => added.length + merged.length;
  String get lastId => merged.isEmpty ? added.last.id : merged.last.after.id;

  String get message {
    if (count == 1) {
      if (merged.isEmpty) {
        final i = added.single;
        return '${i.name} em ${categories[i.category] ?? 'Outros'}';
      }
      final a = merged.single.after;
      return '${a.name}: já estava na lista, agora '
          '${a.unit == 'un' && a.qty == 1
              ? 'é 1'
              : a.unit == 'un'
              ? 'são ${formatQty(a.qty)}'
              : 'são ${formatQty(a.qty, a.unit)}'}';
    }
    if (merged.isEmpty) return '$count itens adicionados';
    final sum = merged.length == 1
        ? '1 já estava na lista e foi somado'
        : '${merged.length} já estavam na lista e foram somados';
    return '$count itens: $sum';
  }
}

final quickAdderProvider = Provider<QuickAdder>((ref) {
  final adder = QuickAdder(ref);
  ref.listen(listProvider, (_, next) {
    final items = next.value;
    if (items != null) adder._reconcile(items);
  });
  return adder;
});

/// Adds to the list at once, summing repeated products.
class QuickAdder {
  QuickAdder(this._ref);
  final Ref _ref;

  /// Own writes that the stream has not echoed yet, so that pressing Enter
  /// twice quickly sums instead of duplicating.
  final Map<String, (ListItem, DateTime)> _ahead = {};

  void _reconcile(List<ListItem> items) {
    final byId = {for (final i in items) i.id: i};
    final now = DateTime.now();
    _ahead.removeWhere(
      (id, a) =>
          byId[id]?.qty == a.$1.qty ||
          now.difference(a.$2) > const Duration(seconds: 2),
    );
  }

  Map<String, ListItem> _current() => {
    for (final i in _ref.read(listProvider).value ?? const <ListItem>[])
      i.id: i,
    for (final a in _ahead.values) a.$1.id: a.$1,
  };

  AddResult? addText(String text) => addEntries(parseQuickAdd(text));

  /// Adds [product] with the quantity typed so far ("2 lei" + Leite).
  AddResult? addProduct(KnownProduct product, {ParsedEntry? typed}) =>
      addEntries([
        typed?.copyWith(name: product.name) ?? ParsedEntry(name: product.name),
      ]);

  AddResult? addEntries(List<ParsedEntry> entries) {
    if (entries.isEmpty) return null;
    final repo = _ref.read(houseRepositoryProvider);
    final index = _ref.read(productIndexProvider);
    final me = _ref.read(currentUserProvider).value?.name ?? '';
    final original = _current();
    final now = DateTime.now();
    final fresh = <String, ListItem>{};
    final changed = <String, ({ListItem after, double delta})>{};

    for (final (n, entry) in entries.indexed) {
      final d = draftFor(entry, index);
      final key = nameKey(d.name);
      ListItem? same;
      double? extra;
      for (final i in [
        ...fresh.values,
        for (final o in original.values) changed[o.id]?.after ?? o,
      ]) {
        if (nameKey(i.name) != key) continue;
        final x =
            convertQty(d.qty, d.unit, i.unit) ??
            (d.unitTyped ? null : d.qty * quickStep(i.unit));
        if (x == null) continue;
        // Prefer the line still to be bought.
        if (same == null || (same.checked && !i.checked)) {
          same = i;
          extra = x;
        }
      }
      if (same == null) {
        final item = ListItem(
          id: repo.newId(),
          name: d.name,
          category: d.category,
          unit: d.unit,
          qty: d.qty,
          emoji: d.emoji,
          imageUrl: d.imageUrl,
          pantryItemId: d.pantryItemId,
          addedByName: me,
          createdAt: now.add(Duration(milliseconds: n)),
        );
        fresh[item.id] = item;
      } else {
        // The price was for the old quantity, so it no longer holds.
        final after = same.copyWith(
          qty: _clean(same.qty + extra!),
          checked: false,
          checkedByName: () => null,
          paidCents: () => null,
          pantryItemId: same.pantryItemId == null ? () => d.pantryItemId : null,
        );
        if (fresh.containsKey(same.id)) {
          fresh[same.id] = after;
        } else {
          changed[same.id] = (
            after: after,
            delta: (changed[same.id]?.delta ?? 0) + extra,
          );
        }
      }
    }

    if (fresh.isNotEmpty) repo.addListItems(fresh.values.toList());
    changed.forEach((id, c) => repo.updateListItem(original[id]!, c.after));
    for (final i in [
      ...fresh.values,
      for (final c in changed.values) c.after,
    ]) {
      _ahead[i.id] = (i, now);
    }
    _reconcile(_ref.read(listProvider).value ?? const []);
    return AddResult(fresh.values.toList(), [
      for (final c in changed.entries)
        (before: original[c.key]!, after: c.value.after, delta: c.value.delta),
    ]);
  }

  /// Subtracts what [result] added, keeping whatever happened since then.
  void undo(AddResult result) {
    final repo = _ref.read(houseRepositoryProvider);
    final current = _current();
    final gone = <String>[];
    void subtract(String id, double qty, {ListItem? before, ListItem? after}) {
      final now = current[id];
      if (now == null) return;
      _ahead.remove(id);
      final left = _clean(now.qty - qty);
      if (left <= 0) {
        gone.add(id);
        return;
      }
      final untouched = after != null && now.qty == after.qty && !now.checked;
      repo.updateListItem(
        now,
        untouched
            ? now.copyWith(
                qty: left,
                checked: before!.checked,
                checkedByName: () => before.checkedByName,
                paidCents: () => before.paidCents,
              )
            : now.copyWith(qty: left),
      );
    }

    for (final i in result.added) {
      subtract(i.id, i.qty);
    }
    for (final m in result.merged) {
      subtract(m.after.id, m.delta, before: m.before, after: m.after);
    }
    if (gone.isNotEmpty) repo.removeListItems(gone);
  }

  static double _clean(double v) => (v * 1000).round() / 1000;
}
