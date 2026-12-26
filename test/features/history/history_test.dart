import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/data/local/local_store.dart';
import 'package:vamos_as_compras/features/history/history_logic.dart';

import '../list/app_harness.dart';

Movement move(double delta, MovementType type, DateTime at) => Movement(
  id: '$delta$at$type',
  pantryItemId: 'p',
  itemName: 'Café',
  delta: delta,
  type: type,
  byUid: 'u',
  byName: 'Ana',
  at: at,
);

Purchase purchase(String id, DateTime at, int cents) => Purchase(
  id: id,
  market: 'Condor',
  at: at,
  items: const [PurchaseItem(name: 'Café', qty: 1, unit: 'un')],
  totalCents: cents,
  source: PurchaseSource.list,
  byName: 'Ana',
);

void main() {
  test('months cross the year', () {
    final months = lastMonths(DateTime(2026, 2, 15), count: 4);
    expect(months.map((m) => '${m.short}${m.year}'), [
      'nov2025', 'dez2025', 'jan2026', 'fev2026', //
    ]);
  });

  test('flow ignores adjustments and cancels undone withdrawals', () {
    final jan = DateTime(2026, 1, 10);
    final flow = flowByMonth(
      [
        move(5, MovementType.purchase, jan),
        move(-2, MovementType.withdrawal, jan),
        move(-1, MovementType.withdrawal, jan.add(const Duration(days: 1))),
        move(1, MovementType.withdrawal, jan.add(const Duration(days: 2))),
        move(-9, MovementType.adjustment, jan),
      ],
      'p',
      lastMonths(jan, count: 2),
    );
    expect(flow.last.bought, 5);
    expect(flow.last.used, 2);
    expect(flow.first.used, 0);
  });

  testWidgets('purchases by month, detail and consumption in text', (t) async {
    final store = await pumpWholeApp(
      t,
      pantry: const [PantryItem(id: 'p', name: 'Café', qty: 1)],
    );
    final now = DateTime.now();
    store.mutate({LocalSection.purchases, LocalSection.movements}, () {
      for (var i = 0; i < 3; i++) {
        store.purchases['c$i'] = purchase('c$i', now, 1050);
      }
      final m = move(-2, MovementType.withdrawal, now);
      store.movements[m.id] = m;
    });
    await t.tap(find.text('Histórico'));
    await t.pumpAndSettle();
    expect(find.text('Condor'), findsNWidgets(3));
    expect(find.textContaining('31,50'), findsOneWidget);
    await t.tap(find.text('Consumo'));
    await t.pumpAndSettle();
    expect(find.textContaining('31,50'), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('2 un'),
      200,
      scrollable: find.byType(Scrollable).hitTestable().last,
    );
    expect(t.takeException(), isNull);
    await t.pumpAndSettle();
  });
}
