/// Small helpers shared by the local and the Firebase implementations.
library;

import '../core/models.dart';
import '../core/repositories.dart';

const localOnlyMessage =
    'O app está em modo local: os dados ficam só neste aparelho. Para ter '
    'conta, convidar a família e sincronizar, é preciso configurar o Firebase.';

/// Repeated increments of 0.1 leave residue such as 0.30000000000000004, which
/// would break the "is it running low?" comparison.
double roundQty(double v) => (v * 1000).roundToDouble() / 1000;

const _accents = 'áàâãäéèêëíìîïóòôõöúùûüç';
const _plain = 'aaaaaeeeeiiiiooooouuuuc';

/// Lowercase, accent-free key so that "Água" sorts next to "Aguardente".
String sortKey(String s) => s.toLowerCase().split('').map((c) {
      final i = _accents.indexOf(c);
      return i < 0 ? c : _plain[i];
    }).join();

List<PantryItem> sortedPantry(Iterable<PantryItem> items) => items.toList()
  ..sort((a, b) => sortKey(a.name).compareTo(sortKey(b.name)));

List<ListItem> sortedList(Iterable<ListItem> items) => items.toList()
  ..sort((a, b) {
    final byDate = a.createdAt.compareTo(b.createdAt);
    return byDate != 0 ? byDate : a.id.compareTo(b.id);
  });

typedef StockChange = ({double qty, PurchaseItem line});

/// Total bought per pantry item. Several lines of the same product (common on
/// receipts) become a single stock change and a single movement.
Map<String, StockChange> _stockByPantryItem(Purchase purchase) {
  final result = <String, StockChange>{};
  for (final line in purchase.items) {
    final id = line.pantryItemId;
    if (id == null || id.isEmpty || line.qty == 0) continue;
    final known = result[id];
    result[id] = (
      qty: roundQty((known?.qty ?? 0) + line.qty),
      line: known?.line ?? line,
    );
  }
  return result;
}

/// What closing [purchase] does to the stock. When it replaces another one,
/// only the difference counts, and items without difference are left out.
Map<String, StockChange> stockChanges(Purchase purchase, Purchase? replaces) {
  if (purchase.replacesId != replaces?.id) {
    throw ArgumentError('replaces.id deve ser igual a purchase.replacesId');
  }
  final now = _stockByPantryItem(purchase);
  if (replaces == null) return now;
  final before = _stockByPantryItem(replaces);
  return {
    for (final id in {...now.keys, ...before.keys})
      id: (
        qty: roundQty((now[id]?.qty ?? 0) - (before[id]?.qty ?? 0)),
        line: (now[id] ?? before[id]!).line,
      ),
  }..removeWhere((_, change) => change.qty == 0);
}

/// Taking stock back is a correction, not consumption.
MovementType purchaseMovementType(double delta) =>
    delta < 0 ? MovementType.adjustment : MovementType.purchase;

AppFailure alreadyReplacedFailure() => AppFailure(
      'Essa compra já foi conferida com outro cupom. Nada foi alterado.',
    );

/// Newest first, without the superseded ones.
List<Purchase> visiblePurchases(Iterable<Purchase> all, int limit) {
  final superseded = {for (final p in all) ?p.replacesId};
  return (all.where((p) => !superseded.contains(p.id)).toList()
        ..sort((a, b) => b.at.compareTo(a.at)))
      .take(limit)
      .toList();
}

/// Same purchase, same item: always the same movement id.
String purchaseMovementId(String purchaseId, String pantryItemId) =>
    '${purchaseId}_$pantryItemId';
