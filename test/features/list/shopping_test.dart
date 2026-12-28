import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/features/list/purchase_id.dart';

import 'app_harness.dart';

Finder key(String k) => find.byKey(Key(k)).hitTestable();
Finder row(String k) => find.byKey(ValueKey(k));

/// Types on the app's own keypad.
Future<void> typeCents(WidgetTester t, String digits) async {
  for (final d in digits.split('')) {
    await t.tap(
      find
          .descendant(of: find.byType(BottomSheet), matching: find.text(d))
          .last,
    );
    await t.pump();
  }
  await t.tap(find.text('OK'));
  await t.pumpAndSettle();
}

String textOf(WidgetTester t, String k) =>
    t.widget<Text>(find.byKey(Key(k))).data!;

Future<void> finish(WidgetTester t) =>
    t.pumpAndSettle(const Duration(seconds: 7));

void main() {
  testWidgets('check, price, live total and close', (t) async {
    final store = await pumpWholeApp(
      t,
      list: [
        item('a', 'Leite', qty: 3, pantryId: 'p1'),
        item('b', 'Vela'),
        item('c', 'Arroz 5 kg', qty: 2, pantryId: 'p2'),
        item('d', 'Prego'),
      ],
      pantry: const [
        PantryItem(id: 'p1', name: 'Leite', qty: 1),
        PantryItem(id: 'p2', name: 'Arroz', unit: 'kg', qty: 1),
      ],
    );
    await t.tap(find.text('Ir às compras'));
    await t.pumpAndSettle();

    // The whole row checks; who did it is recorded.
    await t.tap(find.text('Leite'));
    await finish(t);
    expect(store.list['a']!.checked, isTrue);
    expect(store.list['a']!.checkedByName, 'Você');
    expect(textOf(t, 'cart-progress'), '1 de 4 · 1 sem preço');
    expect(find.text('No carrinho · 1 item'), findsOneWidget);

    // 3 × R$ 4,99 typed as unit price.
    await t.tap(row('price:a'));
    await t.pumpAndSettle();
    await typeCents(t, '499');
    expect(store.list['a']!.paidCents, 1497);
    expect(textOf(t, 'cart-total'), contains('14,97'));
    expect(textOf(t, 'cart-progress'), '1 de 4');

    // Extra product without leaving the screen.
    await t.enterText(key('quick-add-field'), '2 cravo');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await finish(t);
    expect(textOf(t, 'cart-progress'), '1 de 5');

    await t.tap(find.text('Vela'));
    await finish(t);
    await t.tap(find.text('Arroz 5 kg'));
    await finish(t);
    expect(textOf(t, 'cart-progress'), '3 de 5 · 2 sem preço');

    await t.tap(key('shopping-finish'));
    await t.pumpAndSettle();
    expect(
      find.text('2 itens não marcados continuam na lista'),
      findsOneWidget,
    );
    await t.enterText(key('checkout-market'), 'Condor');
    await t.pump();
    // Discount at the till.
    await t.tap(key('checkout-total'));
    await t.pumpAndSettle();
    await typeCents(t, '1400');
    expect(find.textContaining('a menos que a soma'), findsOneWidget);
    await t.tap(key('checkout-save'));
    await t.pumpAndSettle();

    final purchase = store.purchases.values.single;
    expect(purchase.id, purchaseIdFor(['c', 'b', 'a']));
    expect(purchase.market, 'Condor');
    expect(purchase.totalCents, 1400);
    expect(store.list.values.map((i) => i.name), ['Prego', 'Cravo']);
    expect(store.pantry['p1']!.qty, 4);
    expect(store.pantry['p2']!.qty, 11, reason: '2 packs of 5 kg');
    expect(store.pantry[pantryIdFor('b')]!.name, 'Vela');
    expect(store.pantry[pantryIdFor('b')]!.qty, 1);
    expect(find.text('Compra guardada. Veja no Histórico.'), findsOneWidget);
    expect(
      t.getBottomLeft(find.byType(SnackBar)).dy,
      lessThan(t.getTopLeft(key('quick-add-field')).dy),
      reason: 'the message must not cover the add bar',
    );
    await finish(t);

    await t.tap(find.text('Histórico'));
    await t.pumpAndSettle();
    await t.tap(find.text('Condor'));
    await t.pumpAndSettle();
    expect(find.text('Arroz 5 kg'), findsOneWidget);
    expect(find.text('sem preço'), findsNWidgets(2));
  });

  testWidgets('items left out are not created in the pantry', (t) async {
    final store = await pumpWholeApp(
      t,
      list: [item('b', 'Vela', checked: true, paid: 500)],
    );
    await t.tap(find.textContaining('Continuar a compra'));
    await t.pumpAndSettle();
    await t.tap(key('shopping-finish'));
    await t.pumpAndSettle();
    await t.ensureVisible(row('pantry:b'));
    await t.pumpAndSettle();
    await t.tap(row('pantry:b'));
    await t.pump();
    await t.tap(key('checkout-save'));
    await finish(t);
    expect(store.pantry, isEmpty);
    expect(store.purchases.values.single.totalCents, 500);
  });

  testWidgets('asks the price on check without waiting for it', (t) async {
    final store = await pumpWholeApp(
      t,
      askPrice: true,
      list: [item('b', 'Vela')],
    );
    await t.tap(find.text('Ir às compras'));
    await t.pumpAndSettle();
    await t.tap(find.text('Vela'));
    await t.pumpAndSettle();
    expect(store.list['b']!.checked, isTrue);
    await t.tap(find.text('Pular'));
    await t.pumpAndSettle();
    expect(store.list['b']!.checked, isTrue);
    expect(store.list['b']!.paidCents, isNull);
    await t.tap(find.text('Desfazer'));
    await t.pumpAndSettle();
    expect(store.list['b']!.checked, isFalse);
    await finish(t);
  });

  testWidgets('the price follows a quantity change', (t) async {
    final store = await pumpWholeApp(
      t,
      list: [item('b', 'Vela', qty: 3, checked: true, paid: 1000)],
    );
    await t.tap(find.textContaining('Continuar a compra'));
    await t.pumpAndSettle();
    await t.tap(row('qty:b'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Aumentar Vela'));
    await t.pump();
    expect(store.list['b']!.paidCents, 1333);
    await t.tap(find.byTooltip('Diminuir Vela'));
    await t.pump();
    expect(store.list['b']!.paidCents, 1000);
    await finish(t);
  });

  testWidgets('tabs open, keep typed text, rows are 64 dp or more', (t) async {
    await pumpWholeApp(t, list: [item('b', 'Vela')]);
    await t.enterText(key('quick-add-field'), 'meio escrito');
    for (final tab in ['Despensa', 'Histórico', 'Casa', 'Lista']) {
      await t.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(tab),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: tab);
    }
    expect(find.text('meio escrito'), findsOneWidget);
    expect(t.getSize(row('i:b')).height, greaterThanOrEqualTo(64));
  });

  testWidgets('field and undo stay above the keyboard on both screens', (
    t,
  ) async {
    await pumpWholeApp(t, list: [item('b', 'Vela')]);
    for (final shopping in [false, true]) {
      if (shopping) {
        await t.tap(find.text('Ir às compras'));
        await t.pumpAndSettle();
      }
      t.view.viewInsets = const FakeViewPadding(bottom: 300);
      await t.enterText(key('quick-add-field'), 'cravo');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle(const Duration(milliseconds: 300));
      final field = t.getRect(key('quick-add-field'));
      expect(field.bottom, lessThanOrEqualTo(844 - 300));
      expect(field.bottom, greaterThan(844 - 300 - 40));
      final undo = t.getRect(find.text('Desfazer').hitTestable());
      expect(undo.bottom, lessThanOrEqualTo(field.top));
      t.view.resetViewInsets();
      FocusManager.instance.primaryFocus?.unfocus();
      await finish(t);
    }
  });

  testWidgets('messages do not follow to another screen or tab', (t) async {
    await pumpWholeApp(t, list: [item('a', 'Vela'), item('b', 'Prego')]);
    await t.tap(find.text('Ir às compras'));
    await t.pumpAndSettle();
    await t.tap(find.text('Vela'));
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('Vela no carrinho'), findsOneWidget);
    await t.tap(key('shopping-finish'));
    await t.pumpAndSettle();
    expect(find.text('Fechar a compra'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    await t.tap(find.byTooltip('Voltar'));
    await t.pumpAndSettle();

    // Leaving the market with a message on screen.
    await t.tap(find.text('Prego'));
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.byType(SnackBar), findsOneWidget);
    await t.tap(find.byTooltip('Voltar'));
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);

    // From the list to the market, and from one tab to another.
    for (final go in [find.textContaining('Continuar a compra'), null]) {
      await t.drag(find.text('Prego'), const Offset(-350, 0));
      await t.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.text('Prego saiu da lista'), findsOneWidget);
      if (go != null) {
        await t.tap(find.text('Desfazer'));
        await t.pumpAndSettle();
        await t.drag(find.text('Prego'), const Offset(-350, 0));
        await t.pumpAndSettle(const Duration(milliseconds: 300));
        await t.tap(go);
        await t.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
        await t.tap(find.byTooltip('Voltar'));
        await t.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
        await t.enterText(key('quick-add-field'), 'Prego');
        await t.testTextInput.receiveAction(TextInputAction.done);
        FocusManager.instance.primaryFocus?.unfocus();
        await finish(t);
      } else {
        await t.tap(find.text('Casa'));
        await t.pumpAndSettle();
        await t.tap(find.text('Lista'));
        await t.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
      }
    }
  });

  testWidgets('closing asks how much of another measure goes to stock', (
    t,
  ) async {
    final store = await pumpWholeApp(
      t,
      list: [
        item('a', 'Arroz', qty: 2, unit: 'pct', checked: true, pantryId: 'p'),
        item('b', 'Banana', qty: 6, checked: true, pantryId: 'q'),
      ],
      pantry: const [
        PantryItem(id: 'p', name: 'Arroz', unit: 'kg', qty: 1),
        PantryItem(id: 'q', name: 'Banana', unit: 'kg', qty: 1),
      ],
    );
    await t.tap(find.textContaining('Continuar a compra'));
    await t.pumpAndSettle();
    await t.tap(key('shopping-finish'));
    await t.pumpAndSettle();
    await t.ensureVisible(row('stock:a'));
    await t.pumpAndSettle();
    expect(find.text('2 pct de Arroz, no total'), findsOneWidget);
    await t.enterText(row('stock:a'), ',');
    await t.tap(key('checkout-save'));
    await t.pumpAndSettle();
    expect(store.purchases, isEmpty);
    expect(find.textContaining('Digite um número'), findsOneWidget);
    await t.enterText(row('stock:a'), '10');
    await t.tap(key('checkout-save'));
    await finish(t);
    expect(store.pantry['p']!.qty, 11);
    expect(store.pantry['q']!.qty, 1, reason: 'left blank');
    expect(store.pantry, hasLength(2));
    expect(store.purchases.values.single.items.map((i) => (i.qty, i.unit)), [
      (10.0, 'kg'),
      (6.0, 'un'),
    ]);
  });
}
