import 'package:flutter_test/flutter_test.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/features/list/purchase_id.dart';
import 'package:vamos_as_compras/features/list/units.dart';

void main() {
  test('same items in any order give the same id', () {
    expect(purchaseIdFor(['b', 'a', 'c']), purchaseIdFor(['c', 'b', 'a', 'a']));
  });

  test('is stable across app versions and devices', () {
    // Fixed value: changing it would let two app versions duplicate a purchase.
    expect(purchaseIdFor(['a', 'b']), 'f73444b0-2aa7-5430-a450-176ba9ef2435');
  });

  test('different items give different ids', () {
    expect(purchaseIdFor(['a']), isNot(purchaseIdFor(['a', 'b'])));
    expect(purchaseIdFor(['a']), isNot(pantryIdFor('a')));
  });

  test('stock quantity respects units and package', () {
    ListItem item(String name, double qty, String unit) => ListItem(
      id: 'x',
      name: name,
      qty: qty,
      unit: unit,
      createdAt: DateTime(2026),
    );
    expect(stockQty(item('Carne', 500, 'g'), 'kg'), 0.5);
    expect(stockQty(item('Arroz 5 kg', 2, 'un'), 'kg'), 10);
    expect(stockQty(item('Ovos', 12, 'un'), 'dz'), 1);
    expect(stockQty(item('Café', 2, 'pct'), 'un'), 2);
    expect(stockQty(item('Presunto', 1, 'un'), 'g'), isNull);
  });
}
