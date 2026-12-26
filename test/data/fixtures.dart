import 'package:vamos_as_compras/core/models.dart';

final day = DateTime(2026, 1, 10, 9);

ListItem listItem(String id, {String name = 'Leite', DateTime? createdAt}) =>
    ListItem(id: id, name: name, createdAt: createdAt ?? day);

Purchase purchaseOf(
  List<PurchaseItem> items, {
  String id = 'compra-1',
  DateTime? at,
  String? replacesId,
}) =>
    Purchase(
      id: id,
      market: 'Mercado',
      at: at ?? day,
      items: items,
      totalCents: 1000,
      source: PurchaseSource.list,
      byName: 'Ana',
      replacesId: replacesId,
    );

PurchaseItem bought(String? pantryId, double qty, {String name = 'ARROZ T1'}) =>
    PurchaseItem(name: name, qty: qty, unit: 'un', pantryItemId: pantryId);

const rice = PantryItem(id: 'arroz', name: 'Arroz', qty: 2, targetQty: 4);

/// Closed from the list as [closedFromList]; the receipt then shows less rice,
/// the same coffee, no beans and one more product.
final closedFromList = purchaseOf(
  [bought('arroz', 5), bought('cafe', 2), bought('feijao', 3)],
  id: 'lista',
);

/// Dated earlier than what it replaces, as receipts are.
Purchase receiptOfSamePurchase([String id = 'cupom']) => purchaseOf(
      [bought('arroz', 1), bought('arroz', 3), bought('cafe', 2), bought('novo', 1)],
      id: id,
      at: day.subtract(const Duration(minutes: 20)),
      replacesId: 'lista',
    );

const replacementMovements = {
  'arroz': (-1.0, MovementType.adjustment),
  'feijao': (-3.0, MovementType.adjustment),
  'novo': (1.0, MovementType.purchase),
};
