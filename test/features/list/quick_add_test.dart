import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/data/local/local_store.dart';

import 'app_harness.dart';

const _field = Key('quick-add-field');

bool keyboardOpen(WidgetTester t) =>
    t.testTextInput.isVisible &&
    t
        .widget<EditableText>(
          find.descendant(
            of: find.byKey(_field),
            matching: find.byType(EditableText),
          ),
        )
        .focusNode
        .hasFocus;

String fieldText(WidgetTester t) =>
    t.widget<TextField>(find.byKey(_field)).controller!.text;

/// Lets snackbars and the "last added" timer finish.
Future<void> finish(WidgetTester t) =>
    t.pumpAndSettle(const Duration(seconds: 7));

Future<void> enter(WidgetTester t) async {
  await t.testTextInput.receiveAction(TextInputAction.done);
  await t.pumpAndSettle(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('ten items in a row without the keyboard closing', (t) async {
    final store = await pumpWholeApp(t);
    await t.tap(find.byKey(_field));
    await t.pump();
    const names = [
      'leite', 'pão francês', 'tomate', 'arroz', 'queijo prato', 'sabão', //
      'vela azul', 'uva', 'alho', 'detergente',
    ];
    for (final (n, name) in names.indexed) {
      // No new tap on the field: typing continues where it was.
      t.testTextInput.enterText(name);
      await t.pump();
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      expect(keyboardOpen(t), isTrue, reason: name);
      expect(fieldText(t), isEmpty);
      expect(store.list, hasLength(n + 1));
      expect(
        find.text('${n + 1} ${n == 0 ? 'item' : 'itens'} para comprar'),
        findsOneWidget,
      );
    }
    await finish(t);
  });

  testWidgets('several items in one line, with aisle and link', (t) async {
    final store = await pumpWholeApp(
      t,
      pantry: const [
        PantryItem(id: 'p1', name: 'Leite', unit: 'un', category: 'frios'),
      ],
    );
    await t.enterText(
      find.byKey(_field),
      '2 leites, café 500g, 1,5 kg carne moída',
    );
    await t.pump();
    await t.tap(find.text('Adicionar 3'));
    await t.pump();
    expect(keyboardOpen(t), isTrue);
    final items = {for (final i in store.list.values) i.name: i};
    expect(items.keys, {'Leite', 'Café 500 g', 'Carne moída'});
    expect(items['Leite']!.qty, 2);
    expect(items['Leite']!.pantryItemId, 'p1');
    expect(items['Café 500 g']!.category, 'bebidas');
    expect(items['Carne moída']!.unit, 'kg');
    expect(items['Carne moída']!.qty, 1.5);
    expect(items['Carne moída']!.category, 'carnes');
    await finish(t);
  });

  testWidgets('a suggestion adds at once and keeps the keyboard', (t) async {
    final store = await pumpWholeApp(t);
    await t.enterText(find.byKey(_field), 'pão, 2 banan');
    await t.pump();
    await t.tap(find.widgetWithText(ActionChip, 'Banana'));
    await t.pump();
    expect(
      store.list.values.map((i) => (i.name, i.qty)),
      containsAll([('Pão', 1.0), ('Banana', 2.0)]),
    );
    expect(keyboardOpen(t), isTrue);
    expect(fieldText(t), isEmpty);
    await finish(t);
  });

  testWidgets('repeated product adds up, and undo only subtracts', (t) async {
    final store = await pumpWholeApp(t, list: [item('a', 'Vela', qty: 2)]);
    await t.enterText(find.byKey(_field), 'velas');
    await enter(t);
    expect(store.list, hasLength(1));
    expect(store.list['a']!.qty, 3);
    expect(find.text('Vela: já estava na lista, agora são 3'), findsOneWidget);
    // Two more arrive from the other phone before the undo.
    store.mutate({
      LocalSection.list,
    }, () => store.list['a'] = store.list['a']!.copyWith(qty: 5));
    await t.pump();
    await t.tap(find.text('Desfazer'));
    await t.pump();
    expect(store.list['a']!.qty, 4);
    await finish(t);
  });

  testWidgets('undo of new items removes the whole batch', (t) async {
    final store = await pumpWholeApp(t);
    await t.enterText(find.byKey(_field), 'vela, prego');
    await enter(t);
    expect(store.list, hasLength(2));
    await t.tap(find.text('Desfazer'));
    await t.pump();
    expect(store.list, isEmpty);
    await finish(t);
  });

  testWidgets('pasted list keeps line breaks; rows follow aisles', (t) async {
    final store = await pumpWholeApp(t);
    await t.enterText(find.byKey(_field), 'detergente\n2 banana\nleite');
    await enter(t);
    expect(store.list, hasLength(3));
    await finish(t);
    final y = [
      for (final s in ['Hortifrúti', 'Frios e laticínios', 'Limpeza'])
        t.getTopLeft(find.text(s)).dy,
    ];
    expect(y, [...y]..sort());
  });

  testWidgets('swipe removes and undo brings back', (t) async {
    final store = await pumpWholeApp(
      t,
      list: [item('a', 'Vela'), item('b', 'Prego')],
    );
    await t.drag(find.text('Vela'), const Offset(-350, 0));
    await t.pumpAndSettle(const Duration(milliseconds: 500));
    expect(store.list.keys, ['b']);
    await t.tap(find.text('Desfazer'));
    await t.pumpAndSettle();
    expect(store.list.keys, containsAll(['a', 'b']));
    await finish(t);
  });

  testWidgets('works with 200% text', (t) async {
    await pumpWholeApp(
      t,
      textScale: 2,
      list: [item('a', 'Papel higiênico folha dupla', qty: 12)],
    );
    await t.enterText(find.byKey(_field), '2 leite, café');
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('a number without unit is what people count', (t) async {
    final store = await pumpWholeApp(t);
    await t.enterText(
      find.byKey(_field),
      '6 bananas, 2 ovos, 2 arroz, 2 patinho, 3 leite, 2 presunto, '
      'tomate, feijão preto',
    );
    await enter(t);
    expect(
      {for (final i in store.list.values) i.name: (i.qty, i.unit)},
      {
        'Banana': (6.0, 'un'),
        'Ovos': (2.0, 'un'),
        'Arroz': (2.0, 'pct'),
        'Patinho': (2.0, 'kg'),
        'Leite': (3.0, 'L'),
        'Presunto': (2.0, 'un'),
        // No number: the usual measure.
        'Tomate': (1.0, 'kg'),
        'Feijão preto': (1.0, 'kg'),
      },
    );
    await finish(t);
  });

  testWidgets('counted fruit never adds up as kilos', (t) async {
    final store = await pumpWholeApp(
      t,
      list: [
        item('a', 'Banana', unit: 'kg'),
        item('b', 'Ovos', unit: 'dz'),
        item('c', 'Leite', qty: 3),
      ],
    );
    await t.enterText(find.byKey(_field), '6 bananas, 2 ovos, 2 leite');
    await enter(t);
    await t.enterText(find.byKey(_field), 'banana');
    await enter(t);
    expect(store.list['a']!.qty, 2, reason: 'only the bare "banana"');
    expect(store.list['b']!.qty, 1);
    expect(store.list['c']!.qty, 5);
    expect(
      {
        for (final i in store.list.values)
          if (!'abc'.contains(i.id)) i.name: (i.qty, i.unit),
      },
      {'Banana': (6.0, 'un'), 'Ovos': (2.0, 'un')},
    );
    await finish(t);
  });
}
