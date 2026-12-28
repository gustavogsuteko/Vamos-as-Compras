import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vamos_as_compras/core/models.dart';

import '../features/list/app_harness.dart';
import '../widgets/harness.dart' show loadFonts;

Finder _key(String k) => find.byKey(Key(k)).hitTestable();

Future<void> _tab(WidgetTester t, String label) async {
  await t.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await t.pumpAndSettle();
}

/// Everything at its limit: no screen may overflow or crash, and no value may
/// change on the way to the history.
void main() {
  setUpAll(loadFonts);

  for (final (size, scale) in [
    (const Size(360, 740), 1.0),
    (const Size(360, 740), 2.0),
    (const Size(320, 568), 1.0),
  ]) {
    testWidgets('valores extremos em ${size.width}×${size.height}, ${scale}x', (
      t,
    ) async {
      final longName = 'Leite integral longa vida sem lactose ' * 5;
      final store = await pumpWholeApp(
        t,
        textScale: scale,
        list: [
          item(
            'a',
            longName,
            qty: 99999.999,
            unit: 'kg',
            checked: true,
            paid: 99999999,
          ),
          item('b', '🥑👨‍👩‍👧‍👦', qty: .001, unit: 'kg'),
          item('c', 'Umapalavramuitolongasemnenhumespaconomeiodela'),
        ],
        pantry: [
          PantryItem(id: 'p', name: '$longName!', qty: 99999.999, unit: 'pct'),
          const PantryItem(id: 'q', name: 'Negativo', qty: -3),
          const PantryItem(id: 'r', name: '👨‍👩‍👧‍👦', targetQty: 99999),
        ],
      );
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      for (final tab in ['Despensa', 'Histórico', 'Casa', 'Lista']) {
        await _tab(t, tab);
        expect(t.takeException(), isNull, reason: tab);
      }
      await t.tap(find.byTooltip('Ver o que falta na despensa'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: 'sugestões');
      await t.tap(find.byTooltip('Fechar'));
      await t.pumpAndSettle();

      await t.tap(find.textContaining('Continuar a compra'));
      await t.pumpAndSettle();
      await t.tap(_key('shopping-finish'));
      await t.pumpAndSettle();
      await t.drag(find.byType(ListView).first, const Offset(0, -2000));
      await t.pumpAndSettle();
      await t.tap(_key('checkout-save'));
      await t.pumpAndSettle(const Duration(seconds: 7));
      expect(t.takeException(), isNull, reason: 'fechar');

      await _tab(t, 'Histórico');
      await t.tap(find.text('Mercado não informado'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: 'compra');
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      for (final view in ['Consumo', 'Preços']) {
        await t.tap(find.text(view));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: view);
      }
      final purchase = store.purchases.values.single;
      expect(purchase.totalCents, 99999999);
      expect(purchase.items.single.qty, 99999.999);
    });
  }

  testWidgets('digitação estranha nunca trava nem perde item', (t) async {
    final store = await pumpWholeApp(t);
    const odd = [
      '🥑', '0 pregos', '100000 kg cimento', '...', "d'água <b>", //
      '-1 cabide',
    ];
    for (final (n, text) in [...odd, 'x' * 180].indexed) {
      await t.enterText(_key('quick-add-field'), text);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle(const Duration(seconds: 7));
      expect(store.list, hasLength(n + 1), reason: text);
      expect(t.takeException(), isNull, reason: text);
    }
    await t.enterText(_key('quick-add-field'), ' , ;\n ');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle(const Duration(seconds: 7));
    expect(store.list, hasLength(odd.length + 1));
  });
}
