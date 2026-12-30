/// Small helpers shared by the local and the Firebase implementations.
library;

import '../core/brands.dart';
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

/// Brands of all the lines of one product.
String? boughtBrand(Purchase purchase, String pantryItemId) => joinBrands([
      for (final line in purchase.items)
        if (line.pantryItemId == pantryItemId) ...brandsOf(line.brand),
    ]);

/// Taking stock back is a correction, not consumption.
MovementType purchaseMovementType(double delta) =>
    delta < 0 ? MovementType.adjustment : MovementType.purchase;

AppFailure alreadyReplacedFailure() => AppFailure(
      'Essa compra já foi conferida com outro cupom ou anulada. Nada foi '
      'alterado.',
    );

const _voidPrefix = 'anula_';

/// A voided purchase is one replaced by an empty purchase that is never shown.
/// The id depends only on the original, so both phones produce the same one.
String voidIdOf(String purchaseId) => '$_voidPrefix$purchaseId';

Purchase voidingPurchase(Purchase p, String byName) => Purchase(
      id: voidIdOf(p.id),
      market: p.market,
      at: p.at,
      items: const [],
      totalCents: 0,
      source: p.source,
      byName: byName,
      replacesId: p.id,
    );

/// Purchases are never deleted, so saving a voided receipt again needs a new
/// id. It is derived from the old one to stay the same on both phones.
Purchase withNextId(Purchase p) => Purchase.fromMap('${p.id}+', p.toMap());

/// Limits enforced by firestore.rules. One text over them would make the
/// server refuse the whole batch, so texts are cut before being sent.
const _maxLength = {
  'name': 200,
  'itemName': 200,
  'market': 200,
  'category': 60,
  'receiptKey': 60,
  'unit': 20,
  'addedByName': 80,
  'checkedByName': 80,
  'byName': 80,
  'emoji': 40,
  'brand': 200,
  'preferredBrand': 200,
  'imageCredit': 1000,
};

String clip(String text, int max) {
  if (text.length <= max) return text;
  // Never cut an emoji in half.
  final splits = (text.codeUnitAt(max - 1) & 0xFC00) == 0xD800;
  return text.substring(0, splits ? max - 1 : max).trimRight();
}

Map<String, Object?> withinLimits(Map<String, Object?> doc) => doc.map((k, v) {
      if (v is! String) return MapEntry(k, v);
      if (k == 'name' && v.trim().isEmpty) return MapEntry(k, 'Sem nome');
      // Half a link is useless.
      if (k == 'imageUrl') return MapEntry(k, v.length > 2000 ? null : v);
      final max = _maxLength[k];
      return MapEntry(k, max == null ? v : clip(v, max));
    });

/// Newest first, without the superseded and the voided ones.
List<Purchase> visiblePurchases(Iterable<Purchase> all, int limit) {
  final superseded = {for (final p in all) ?p.replacesId};
  return (all
          .where((p) =>
              !superseded.contains(p.id) && !p.id.startsWith(_voidPrefix))
          .toList()
        ..sort((a, b) => b.at.compareTo(a.at)))
      .take(limit)
      .toList();
}

/// Same purchase, same item: always the same movement id.
String purchaseMovementId(String purchaseId, String pantryItemId) =>
    '${purchaseId}_$pantryItemId';
