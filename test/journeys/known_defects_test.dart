/// Defects found by QA, written as the expected behaviour. Each one is skipped
/// while open: remove its `skip` together with the fix.
/// Run them all with: flutter test --run-skipped test/journeys/known_defects_test.dart
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/firebase/firebase_house_repository.dart';
import 'package:vamos_as_compras/data/providers.dart';
import 'package:vamos_as_compras/features/list/list_logic.dart';
import 'package:vamos_as_compras/features/receipt/receipt_draft.dart';
import 'package:vamos_as_compras/theme/app_theme.dart';
import 'package:vamos_as_compras/widgets/widgets.dart';

import '../data/rules_firestore.dart';
import '../features/list/app_harness.dart';
import '../widgets/harness.dart' show loadFonts;

Finder _key(String k) => find.byKey(Key(k)).hitTestable();

Future<void> _finish(WidgetTester t) =>
    t.pumpAndSettle(const Duration(seconds: 7));

Future<void> _add(WidgetTester t, String text) async {
  await t.enterText(_key('quick-add-field'), text);
  await t.testTextInput.receiveAction(TextInputAction.done);
  await _finish(t);
}

class _Online implements SessionRepository {
  @override
  bool get isLocalOnly => false;
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

void main() {
  group('dois celulares', () {
    late FirebaseHouseRepository a, b;
    setUp(() async {
      final db = RulesFirestore(); // Refuses what the real rules refuse.
      await db.collection('houses').doc('h').set({'name': 'Casa'});
      FirebaseHouseRepository phone(String uid) => FirebaseHouseRepository(
        db: db,
        user: AppUser(uid: uid, name: uid, houseId: 'h'),
      );
      a = phone('a');
      b = phone('b');
    });

    test('D1 fechar com um item a mais não soma os outros de novo', () async {
      const pantry = [
        PantryItem(id: 'p', name: 'Leite'),
        PantryItem(id: 'q', name: 'Café'),
      ];
      for (final p in pantry) {
        a.savePantryItem(p, isNew: true);
      }
      final milk = item('1', 'Leite', qty: 3, paid: 1500, pantryId: 'p');
      final coffee = item('2', 'Café', paid: 2000, pantryId: 'q');
      a.addListItems([milk, coffee]);
      await pumpEventQueue();
      void close(FirebaseHouseRepository phone, List<ListItem> items) {
        final c = Closing(items, pantry).build(
          market: 'Condor',
          totalCents: cartTotals(items).cents,
          byName: '',
          at: DateTime(2026),
          createInPantry: const {},
        );
        phone.closePurchase(c.purchase, listItemIds: c.listItemIds);
      }

      // The second one still had not received the first closing (no signal).
      close(a, [milk, coffee]);
      close(b, [milk]);
      await pumpEventQueue();
      final stock = {for (final p in await a.watchPantry().first) p.id: p.qty};
      expect(stock['p'], 3);
    });

    test('D2 os dois somam o mesmo item e nada se perde', () async {
      final milk = item('1', 'Leite');
      a.addListItems([milk]);
      await pumpEventQueue();
      a.updateListItem(milk, milk.copyWith(qty: 3)); // +2
      b.updateListItem(milk, milk.copyWith(qty: 2)); // +1
      await pumpEventQueue();
      expect((await a.watchList().first).single.qty, 4);
    });
  });

  test('D3 cupom: 2 pacotes de 5 kg são 10 kg na despensa', () {
    final line =
        DraftItem(id: 0, name: 'ARROZ TIO JOAO 5KG', qty: 2, totalCents: 5000)
          ..link = PantryLink.existing
          ..pantryItemId = 'p';
    final saved = buildReceiptSave(
      fallbackId: 'n',
      accessKey: null,
      market: 'Condor',
      at: DateTime(2026),
      totalCents: 5000,
      byName: '',
      items: [line],
      addToPantry: true,
      pantry: const [PantryItem(id: 'p', name: 'Arroz', unit: 'kg')],
      list: const [],
      newId: () => 'x',
    );
    expect(saved.purchase.items.single.qty, 10);
  });

  for (final (text, qty, unit) in [
    ('6 bananas', 6.0, 'un'),
    ('2 ovos', 2.0, 'un'),
  ]) {
    testWidgets('D4 "$text" não vira quilo nem dúzia', (t) async {
      final store = await pumpWholeApp(t);
      await _add(t, text);
      final line = store.list.values.single;
      expect((line.qty, line.unit), (qty, unit));
    });
  }

  testWidgets('D5 contagem "1.000" g é mil, como o app mostra', (t) async {
    final store = await pumpWholeApp(
      t,
      pantry: const [
        PantryItem(id: 'p', name: 'Farinha', unit: 'g', qty: 500),
      ],
    );
    await t.tap(find.text('Despensa'));
    await t.pumpAndSettle();
    await t.tap(find.text('Farinha'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Contei e tem'), '1.000');
    await t.tap(find.text('Corrigir'));
    await _finish(t);
    expect(store.pantry['p']!.qty, 1000);
  });

  testWidgets('D6 cupom fecha a compra: não sobra item marcado', (t) async {
    final store = await pumpWholeApp(
      t,
      list: [
        item('a', 'Leite', checked: true, paid: 500),
        item('b', 'Vela', checked: true, paid: 300),
      ],
    );
    await t.tap(find.textContaining('Continuar a compra'));
    await t.pumpAndSettle();
    await t.tap(_key('shopping-finish'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Fechar pelo cupom fiscal'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(find.text('Fechar pelo cupom fiscal'));
    await t.pumpAndSettle();
    await t.tap(find.text('Digitar os itens'));
    await t.pumpAndSettle();
    await t.tap(find.text('Adicionar item'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('item-name')), 'Leite');
    await t.enterText(find.byKey(const Key('item-qty')), '1');
    await t.enterText(find.byKey(const Key('item-total')), '5,00');
    await t.ensureVisible(find.text('Pronto'));
    await t.tap(find.text('Pronto'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.byKey(const Key('total')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.enterText(find.byKey(const Key('total')), '5,00');
    await t.pumpAndSettle();
    // The review asks what to do with the candle before saving.
    await t.tap(find.text('Salvar compra'));
    await _finish(t);
    expect(store.purchases, isEmpty);
    await t.scrollUntilVisible(
      find.text('Incluir sem valor'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(find.text('Incluir sem valor'));
    await t.pumpAndSettle();
    await t.tap(find.text('Incluir sem valor'));
    await t.pumpAndSettle();
    await t.tap(find.text('Salvar compra'));
    await _finish(t);
    expect(store.purchases, hasLength(1));
    expect(store.list.values.where((i) => i.checked), isEmpty);
  });

  testWidgets('D7 aviso de "aguardando internet" some ao sincronizar', (
    t,
  ) async {
    final pending = StreamController<bool>.broadcast();
    addTearDown(pending.close);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          sessionRepositoryProvider.overrideWithValue(_Online()),
          pendingWritesProvider.overrideWith((ref) => pending.stream),
          errorsProvider.overrideWith((ref) => const Stream.empty()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: SyncBanner()),
        ),
      ),
    );
    Future<void> say(bool v, Duration then) async {
      pending.add(v);
      await t.pump();
      await t.pump(then);
    }

    await say(true, const Duration(seconds: 3));
    await say(false, const Duration(milliseconds: 500)); // "Tudo sincronizado"
    await say(true, const Duration(milliseconds: 100)); // a quick check…
    await say(false, const Duration(minutes: 1)); // …confirmed at once
    expect(find.textContaining('Aguardando internet'), findsNothing);
  });

  testWidgets('D8 sugestão não repete o tamanho da embalagem', (t) async {
    final store = await pumpWholeApp(
      t,
      pantry: const [PantryItem(id: 'p', name: 'Arroz 5 kg')],
    );
    await t.enterText(_key('quick-add-field'), 'arroz 5kg');
    await t.pump();
    await t.tap(find.widgetWithText(ActionChip, 'Arroz 5 kg'));
    await _finish(t);
    expect(store.list.values.single.name, 'Arroz 5 kg');
  });

  testWidgets('D9 mudar o nome na lista não cria outro na despensa', (
    t,
  ) async {
    final store = await pumpWholeApp(
      t,
      list: [item('a', 'Leite', pantryId: 'p')],
      pantry: const [PantryItem(id: 'p', name: 'Leite')],
    );
    await t.tap(find.text('Leite'));
    await t.pumpAndSettle();
    await t.enterText(
      find.widgetWithText(TextFormField, 'Nome'),
      'Leite Tirol',
    );
    await t.tap(find.byTooltip('Fechar'));
    await _finish(t);
    expect(store.list['a']!.pantryItemId, 'p');
  });

  testWidgets('D10 no mercado, o nome continua legível com texto a 200%', (
    t,
  ) async {
    await loadFonts();
    await pumpWholeApp(
      t,
      textScale: 2,
      list: [
        item('a', 'Leite', qty: 1.5, unit: 'kg', checked: true, paid: 12990),
      ],
    );
    t.view.physicalSize = const Size(360, 740);
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Continuar a compra'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(t.getSize(find.text('Leite')).width, greaterThan(60));
  });

  testWidgets('D11 mensagem com nome comprido cabe na tela', (t) async {
    await loadFonts();
    await pumpWholeApp(t, textScale: 2);
    t.view.physicalSize = const Size(360, 740);
    await _add(t, 'palavra ' * 12);
    expect(t.takeException(), isNull);
  });
}
