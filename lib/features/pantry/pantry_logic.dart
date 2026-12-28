/// Derived state and operations of the pantry, shared by its screens.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/planner.dart';
import '../../core/repositories.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';

final pantryByIdProvider = Provider.autoDispose<Map<String, PantryItem>>(
  (ref) => {
    for (final i in ref.watch(pantryProvider).value ?? const <PantryItem>[])
      i.id: i,
  },
);

final consumptionProvider = Provider.autoDispose<Map<String, Consumption>>(
  (ref) => consumptionByItem(
    pantry: ref.watch(pantryProvider).value ?? const [],
    movements: ref.watch(movementsProvider).value ?? const [],
    now: DateTime.now(),
  ),
);

/// Loading until pantry, list, movements and purchases are all known, so that
/// something already on the list is never suggested by accident.
final pantrySuggestionsProvider =
    Provider.autoDispose<AsyncValue<List<PurchaseSuggestion>>>((ref) {
      final pantry = ref.watch(pantryProvider);
      final movements = ref.watch(movementsProvider);
      final purchases = ref.watch(purchasesProvider);
      final list = ref.watch(listProvider);
      final sources = <AsyncValue<Object?>>[pantry, movements, purchases, list];
      for (final s in sources) {
        if (s.hasValue) continue;
        return s.hasError
            ? AsyncError(s.error!, s.stackTrace ?? StackTrace.empty)
            : const AsyncLoading();
      }
      return AsyncData(
        suggestPurchases(
          pantry: pantry.requireValue,
          movements: movements.requireValue,
          purchases: purchases.requireValue,
          list: list.requireValue,
          now: DateTime.now(),
        ),
      );
    });

enum StockStatus {
  /// Below zero: two phones withdrew the same units while offline.
  recount('Confira a contagem'),
  ended('Acabou'),
  low('Acabando'),
  ok('Ok');

  const StockStatus(this.label);
  final String label;
}

StockStatus stockStatus(PantryItem item, Consumption? use) {
  if (item.qty < 0) return StockStatus.recount;
  if (item.qty == 0) return StockStatus.ended;
  return item.isLow || (use?.endsSoon ?? false)
      ? StockStatus.low
      : StockStatus.ok;
}

/// Counts for the "Acabando" filter. Minimum and target zero = not replaced.
bool needsAttention(PantryItem item, Consumption? use) =>
    item.qty < 0 ||
    (item.minQty > 0 || item.targetQty > 0) &&
        stockStatus(item, use) != StockStatus.ok;

/// A line of the pantry: a category header ([id] null) or an item.
typedef PantryRowKey = ({String category, int count, String? id});

/// Compared by content, so a withdrawal that does not change which rows exist
/// does not rebuild the list, only the affected row.
@immutable
class PantryRows {
  const PantryRows(this.rows);
  final List<PantryRowKey> rows;

  @override
  bool operator ==(Object other) =>
      other is PantryRows && listEquals(rows, other.rows);
  @override
  int get hashCode => Object.hashAll(rows);
}

final pantryRowsProvider = Provider.autoDispose
    .family<PantryRows, ({String query, bool onlyLow})>((ref, filter) {
      final query = normalizeName(filter.query);
      final use = filter.onlyLow
          ? ref.watch(consumptionProvider)
          : const <String, Consumption>{};
      final groups = {for (final c in categories.keys) c: <PantryItem>[]};
      final items = ref.watch(pantryProvider).value ?? const <PantryItem>[];
      for (final item in items) {
        if (!normalizeName(item.name).contains(query)) continue;
        if (filter.onlyLow && !needsAttention(item, use[item.id])) continue;
        (groups[item.category] ?? groups['outros']!).add(item);
      }
      return PantryRows([
        for (final MapEntry(key: category, value: items) in groups.entries)
          if (items.isNotEmpty) ...[
            (category: category, count: items.length, id: null),
            for (final i in items) (category: category, count: 0, id: i.id),
          ],
      ]);
    });

final lowCountProvider = Provider.autoDispose<int>((ref) {
  final use = ref.watch(consumptionProvider);
  final items = ref.watch(pantryByIdProvider).values;
  return items.where((i) => needsAttention(i, use[i.id])).length;
});

/// Pantry operations. Holds the repository instead of a `ref` because "undo"
/// may be tapped after the widget that started the action is gone.
class PantryActions {
  PantryActions(this._repo);
  factory PantryActions.of(WidgetRef ref) =>
      PantryActions(ref.read(houseRepositoryProvider));

  final HouseRepository _repo;

  void withdraw(BuildContext context, PantryItem item, double qty) {
    HapticFeedback.lightImpact();
    _repo.movePantry(item, -qty, MovementType.withdrawal);
    showUndo(
      context,
      'Você retirou ${formatQty(qty, item.unit)} de ${item.name}',
      () => _repo.movePantry(item, qty, MovementType.withdrawal),
    );
  }

  /// "I counted and there are [counted]": records only the difference.
  void count(BuildContext context, PantryItem item, double counted) {
    final delta = cleanQty(counted - item.qty);
    if (delta == 0) {
      showMessage(context, 'A contagem de ${item.name} já estava certa');
      return;
    }
    _repo.movePantry(item, delta, MovementType.adjustment);
    showUndo(
      context,
      '${item.name}: agora ${formatQty(counted, item.unit)}',
      () => _repo.movePantry(item, -delta, MovementType.adjustment),
    );
  }

  void delete(BuildContext context, PantryItem item) {
    _repo.deletePantryItem(item.id);
    showUndo(
      context,
      '${item.name} saiu da despensa',
      () => _repo.savePantryItem(item, isNew: true),
    );
  }

  /// Applies the opposite of [movement] on top of the current stock, so what
  /// anyone else did in between is kept.
  void undoMovement(BuildContext context, PantryItem item, Movement movement) {
    if (movement.delta > 0 && item.qty < movement.delta) {
      showMessage(
        context,
        'Constam só ${formatQty(shownQty(item), item.unit)} de ${item.name}. '
        'Corrija a contagem na folha do item.',
      );
      return;
    }
    _repo.movePantry(item, -movement.delta, movement.type);
  }
}

/// Two offline withdrawals can take the stored stock below zero.
double shownQty(PantryItem item) => item.qty < 0 ? 0 : item.qty;

void showMessage(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
