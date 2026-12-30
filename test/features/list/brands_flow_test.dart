import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vamos_as_compras/core/models.dart';

import 'app_harness.dart';

void main() {
  testWidgets('marca: aparece na lista, muda na compra e na despensa', (
    t,
  ) async {
    final store = await pumpWholeApp(
      t,
      list: [item('l', 'Arroz', unit: 'kg', pantryId: 'arroz')],
      pantry: const [
        PantryItem(
          id: 'arroz',
          name: 'Arroz',
          unit: 'kg',
          qty: 2,
          targetQty: 5,
          brand: 'Camil, Prato Fino',
          preferredBrand: 'Tio João',
        ),
      ],
    );
    expect(
      find.text('Tio João · em casa há Camil e Prato Fino'),
      findsOneWidget,
    );
    await t.tap(find.text('Arroz'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('item-brand')), 'Camil');
    await t.tapAt(const Offset(200, 20));
    await t.pumpAndSettle();
    expect(store.list['l']!.brand, 'Camil');
    expect(find.text('Camil · em casa há Prato Fino'), findsOneWidget);

    await t.tap(find.text('Despensa'));
    await t.pumpAndSettle();
    expect(find.text('2 marcas: Camil e Prato Fino'), findsOneWidget);
    await t.tap(find.text('2 marcas: Camil e Prato Fino'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Acabou Camil'));
    await t.pumpAndSettle();
    expect(store.pantry['arroz']!.brand, 'Prato Fino');
    expect(find.text('Marca em casa: Prato Fino'), findsOneWidget);

    await t.tap(find.text('Editar'));
    await t.pumpAndSettle();
    final preferred = find.widgetWithText(TextField, 'Marca preferida');
    await t.ensureVisible(preferred);
    await t.enterText(preferred, 'Prato Fino');
    await t.ensureVisible(find.text('Salvar'));
    await t.tap(find.text('Salvar'));
    await t.pumpAndSettle();
    expect(store.pantry['arroz']!.preferredBrand, 'Prato Fino');
    expect(store.pantry['arroz']!.qty, 2);
  });
}
