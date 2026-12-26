import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/firebase/firebase_house_repository.dart';

import 'fixtures.dart';
import 'rules_firestore.dart';

void main() {
  late RulesFirestore db;
  late FirebaseHouseRepository ana, bia;

  FirebaseHouseRepository open(String uid, String name) =>
      FirebaseHouseRepository(
        db: db,
        user: AppUser(uid: uid, name: name, houseId: 'casa'),
      );

  CollectionReference<Map<String, dynamic>> docs(String name) =>
      db.collection('houses').doc('casa').collection(name);

  Future<List<PantryItem>> pantry() => ana.watchPantry().first;

  setUp(() {
    db = RulesFirestore();
    ana = open('ana', 'Ana');
    bia = open('bia', 'Bia');
  });

  test('retiradas simultâneas nos dois celulares se somam', () async {
    ana.savePantryItem(rice.copyWith(qty: 10), isNew: true);
    await pumpEventQueue();
    // Both phones still hold the same stale copy of the item.
    for (var i = 0; i < 3; i++) {
      ana.movePantry(rice, -1, MovementType.withdrawal);
      bia.movePantry(rice, -0.5, MovementType.withdrawal);
    }
    await pumpEventQueue();
    expect((await pantry()).single.qty, 5.5);
    final movements = await ana.watchMovements().first;
    expect(movements, hasLength(6));
    expect(movements.map((m) => m.byName).toSet(), {'Ana', 'Bia'});
    expect(movements.map((m) => m.byUid).toSet(), {'ana', 'bia'});
  });

  test('editar detalhes não mexe no estoque', () async {
    ana.savePantryItem(rice, isNew: true);
    await pumpEventQueue();
    bia.savePantryItem(rice.copyWith(name: 'Arroz integral', qty: 50),
        isNew: false);
    await pumpEventQueue();
    final item = (await pantry()).single;
    expect((item.name, item.qty), ('Arroz integral', 2));
  });

  test('edições de campos diferentes do mesmo item não se atropelam', () async {
    final before = listItem('leite');
    ana.addListItems([before]);
    await pumpEventQueue();
    ana.updateListItem(before,
        before.copyWith(checked: true, checkedByName: () => 'Ana'));
    bia.updateListItem(before, before.copyWith(qty: 3));
    await pumpEventQueue();
    final item = (await ana.watchList().first).single;
    expect((item.checked, item.checkedByName, item.qty), (true, 'Ana', 3));
  });

  test('fechamento repetido, até em outro aparelho, conta uma vez', () async {
    ana.savePantryItem(rice, isNew: true);
    ana.addListItems([listItem('a'), listItem('b')]);
    await pumpEventQueue();
    void close(HouseRepository repo) => repo.closePurchase(
          purchaseOf([
            bought('arroz', 1),
            bought('arroz', 2),
            bought('novo', 3),
            bought(null, 9),
          ]),
          listItemIds: ['a'],
          newPantryItems: const [PantryItem(id: 'novo', name: 'Café')],
        );
    close(ana);
    close(ana);
    await pumpEventQueue();
    close(bia);
    close(open('ana', 'Ana')); // App reopened.
    await pumpEventQueue();
    expect(
      {for (final i in await pantry()) i.name: i.qty},
      {'Arroz': 5, 'Café': 3},
    );
    expect((await ana.watchList().first).map((i) => i.id), ['b']);
    expect(await ana.watchPurchases().first, hasLength(1));
    expect(await ana.watchMovements().first, hasLength(2));
  });

  test('cupom que substitui a compra aplica só a diferença, uma vez', () async {
    final messages = <String>[];
    bia.errors.listen((e) => messages.add(e.message));
    ana.closePurchase(closedFromList);
    await pumpEventQueue();
    void replace(HouseRepository repo, [String id = 'cupom']) =>
        repo.closePurchase(
          receiptOfSamePurchase(id),
          newPantryItems: const [PantryItem(id: 'novo', name: 'Café')],
          replaces: closedFromList,
        );
    replace(ana);
    replace(ana);
    await pumpEventQueue();
    replace(bia); // Same receipt on the other phone.
    await pumpEventQueue();
    expect(messages, isEmpty);
    replace(bia, 'outro-id'); // Same receipt, but its key was not read.
    await pumpEventQueue();
    expect(messages, [contains('já foi conferida')]);
    expect({for (final i in await pantry()) i.id: i.qty},
        {'arroz': 4, 'cafe': 2, 'feijao': 0, 'novo': 1});
    expect((await ana.watchPurchases(limit: 1).first).map((p) => p.id),
        ['cupom']);
    expect((await docs('purchases').get()).size, 2);
    final movements = await ana.watchMovements().first;
    expect(movements, hasLength(6));
    expect({
      for (final m in movements)
        if (m.id.startsWith('cupom')) m.pantryItemId: (m.delta, m.type),
    }, replacementMovements);
  });

  test('correção para menos não ressuscita item apagado', () async {
    ana.closePurchase(closedFromList);
    await pumpEventQueue();
    bia.deletePantryItem('feijao');
    await pumpEventQueue();
    ana.closePurchase(receiptOfSamePurchase(), replaces: closedFromList);
    await pumpEventQueue();
    expect((await pantry()).map((i) => i.id), isNot(contains('feijao')));
  });

  test('compra não troca o nome da despensa pelo nome do cupom', () async {
    ana.savePantryItem(rice, isNew: true);
    await pumpEventQueue();
    ana.closePurchase(purchaseOf([bought('arroz', 1, name: 'ARZ TP1 5KG')]));
    await pumpEventQueue();
    expect((await pantry()).single.name, 'Arroz');
  });

  test('item apagado durante a compra volta com nome e quantidade', () async {
    ana.savePantryItem(rice, isNew: true);
    await pumpEventQueue();
    await pantry(); // Ana's phone knows the item.
    bia.deletePantryItem('arroz');
    await pumpEventQueue();
    ana.closePurchase(purchaseOf([bought('arroz', 3)]));
    await pumpEventQueue();
    final item = (await pantry()).single;
    expect((item.name, item.qty, item.targetQty), ('Arroz', 3, 4));
    // Used up later, it must stay visible to be suggested for the list.
    bia.movePantry(item, -3, MovementType.withdrawal);
    await pumpEventQueue();
    expect((await pantry()).single.qty, 0);
    expect(await ana.watchPurchases().first, hasLength(1));
  });

  test('retirada de item já apagado não ressuscita o item', () async {
    ana.savePantryItem(rice, isNew: true);
    await pumpEventQueue();
    bia.deletePantryItem('arroz');
    await pumpEventQueue();
    ana.movePantry(rice, -1, MovementType.withdrawal);
    await pumpEventQueue();
    expect(await pantry(), isEmpty);
    expect(await ana.watchMovements().first, hasLength(1));
  });

  test('desfazer exclusão devolve o item inteiro', () async {
    ana.savePantryItem(rice, isNew: true);
    await pumpEventQueue(); // The fake, unlike the SDK, does not queue writes.
    ana.deletePantryItem('arroz');
    await pumpEventQueue();
    ana.savePantryItem(rice, isNew: true);
    await pumpEventQueue();
    expect((await pantry()).single.qty, 2);
  });

  test('editar item apagado avisa em português, uma vez só', () async {
    final messages = <String>[];
    ana.errors.listen((e) => messages.add(e.message));
    for (final id in ['x', 'y']) {
      ana.updateListItem(listItem(id), listItem(id).copyWith(checked: true));
    }
    await pumpEventQueue();
    expect(messages, [contains('apagado em outro celular')]);
    expect(await ana.watchList().first, isEmpty);
  });

  test('150 itens, todos novos, cabem em um lote', () async {
    final ids = [for (var i = 0; i < 150; i++) 'i$i'];
    ana.addListItems([for (final id in ids) listItem(id)]);
    await pumpEventQueue();
    db.batches.clear();
    ana.closePurchase(
      purchaseOf([for (final id in ids) bought(id, 1)]),
      listItemIds: ids,
      newPantryItems: [for (final id in ids) PantryItem(id: id, name: id)],
    );
    await pumpEventQueue(times: 3000);
    expect(db.batches, [451]);
    expect(await pantry(), hasLength(150));
    expect(await ana.watchList().first, isEmpty);
  });

  test('listas enormes são divididas em lotes de até 500', () async {
    ana.addListItems([for (var i = 0; i < 1100; i++) listItem('$i')]);
    await pumpEventQueue(times: 5000);
    expect(db.batches..sort(), [100, 500, 500]);
  });

  test('compra recusada avisa e pode ser tentada de novo', () async {
    final messages = <String>[];
    ana.errors.listen((e) => messages.add(e.message));
    db.refuseWith =
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
    ana.closePurchase(purchaseOf([bought('arroz', 1)]));
    await pumpEventQueue();
    expect(messages, [contains('A nuvem recusou')]);
    db.refuseWith = null;
    ana.closePurchase(purchaseOf([bought('arroz', 1)]));
    await pumpEventQueue();
    expect(await ana.watchPurchases().first, hasLength(1));
  });

  test('pendência aparece enquanto a escrita não é confirmada', () async {
    final states = <bool>[];
    final sub = ana.watchPendingWrites().listen(states.add);
    await pumpEventQueue();
    ana.addListItems([listItem('a')]);
    await pumpEventQueue();
    expect(states, [false, true, false]);
    await sub.cancel();
  });

  group('item da lista só fecha uma vez', () {
    late List<String> messages;
    setUp(() async {
      messages = [];
      bia.errors.listen((e) => messages.add(e.message));
      ana.addListItems([
        for (final id in ['leite', 'cafe', 'pao']) listItem(id),
      ]);
      await pumpEventQueue();
      for (final id in ['leite', 'pao']) {
        bia.updateListItem(listItem(id),
            listItem(id).copyWith(checked: true, paidCents: () => 500));
      }
      await pumpEventQueue();
    });

    void close(HouseRepository repo, List<String> ids) => repo.closePurchase(
          purchaseOf([for (final id in ids) bought('p-$id', 1)],
              id: ids.join('-')),
          listItemIds: ids,
        );

    test('lote recusado não soma nada e mantém marcado o que só B tinha',
        () async {
      close(ana, ['leite', 'cafe']);
      close(bia, ['leite', 'pao']);
      await pumpEventQueue();
      expect(messages, [contains('continuam marcados')]);
      final left = (await ana.watchList().first).single;
      expect((left.id, left.checked, left.paidCents), ('pao', true, 500));
      expect({for (final i in await pantry()) i.id: i.qty},
          {'p-leite': 1, 'p-cafe': 1});
      close(bia, ['pao']);
      await pumpEventQueue();
      expect(await ana.watchList().first, isEmpty);
      expect(await pantry(), hasLength(3));
    });

    test('recusa na hora quando já sabe do fechamento', () async {
      close(ana, ['leite']);
      await pumpEventQueue();
      await bia.watchList().first;
      final before = db.batches.length;
      close(bia, ['leite', 'pao']);
      await pumpEventQueue();
      expect(messages, hasLength(1));
      expect(db.batches, hasLength(before));
    });

    test('item removido pelo outro não derruba a compra', () async {
      bia.removeListItems(['leite']);
      await pumpEventQueue();
      close(ana, ['leite', 'cafe']);
      await pumpEventQueue();
      expect(await ana.watchPurchases().first, hasLength(1));
      expect((await ana.watchList().first).map((i) => i.id), ['pao']);
    });

    test('remover e desfazer continua funcionando', () async {
      final all = await ana.watchList().first;
      ana.removeListItems([for (final i in all) i.id]);
      await pumpEventQueue();
      expect(await ana.watchList().first, isEmpty);
      ana.addListItems(all);
      await pumpEventQueue();
      expect(await ana.watchList().first, hasLength(3));
      close(ana, ['leite']);
      await pumpEventQueue();
      expect(await ana.watchList().first, hasLength(2));
    });

    test('itens fechados há mais de 31 dias são apagados', () async {
      close(ana, ['leite', 'cafe']);
      await pumpEventQueue();
      await docs('list').doc('leite').update({
        'closedAt': Timestamp.fromDate(
            DateTime.now().subtract(const Duration(days: 32))),
      });
      await open('ana', 'Ana').watchList().first;
      await pumpEventQueue();
      expect((await docs('list').get()).docs.map((d) => d.id),
          unorderedEquals(['cafe', 'pao']));
    });
  });

  test('quantidade na lista: soma as mudanças dos dois, com toque rápido e '
      'troca de unidade', () async {
    final milk = listItem('leite').copyWith(qty: 2);
    ana.addListItems([milk]);
    await pumpEventQueue();
    // Second tap before the screen received the first one.
    ana.updateListItem(milk, milk.copyWith(qty: 3));
    ana.updateListItem(milk, milk.copyWith(qty: 4));
    bia.updateListItem(milk, milk.copyWith(qty: 1));
    await pumpEventQueue();
    var now = (await ana.watchList().first).single;
    expect(now.qty, 3);
    ana.updateListItem(now, now.copyWith(qty: 1.5, unit: 'kg'));
    await pumpEventQueue();
    now = (await ana.watchList().first).single;
    expect((now.qty, now.unit), (1.5, 'kg'));
    // Both cut it down at once: never shown below zero, and editable again.
    ana.updateListItem(now, now.copyWith(qty: 0.5));
    bia.updateListItem(now, now.copyWith(qty: 0.5));
    await pumpEventQueue();
    now = (await ana.watchList().first).single;
    expect(now.qty, greaterThan(0));
    ana.updateListItem(now, now.copyWith(qty: 5));
    await pumpEventQueue();
    expect((await ana.watchList().first).single.qty, 5);
  });

  test('textos acima do limite das regras são cortados', () async {
    final long = '${'a' * 199}😀${'b' * 100}';
    ana.savePantryItem(PantryItem(id: 'p', name: long), isNew: true);
    ana.addListItems([listItem('l', name: long), listItem('m', name: ' ')]);
    ana.closePurchase(purchaseOf([bought('q', 1, name: long)]));
    await pumpEventQueue();
    final names = [
      for (final i in await pantry()) i.name,
      for (final i in await ana.watchList().first) i.name,
      for (final p in await ana.watchPurchases().first) p.items.single.name,
      for (final m in await ana.watchMovements().first) m.itemName,
    ];
    expect(names, hasLength(6));
    expect(names.where((n) => n != 'Sem nome').toSet(), {'a' * 199});
  });

  test('anular devolve o estoque uma vez, some do histórico e permite salvar '
      'o mesmo cupom de novo', () async {
    final messages = <String>[];
    for (final repo in [ana, bia]) {
      repo.errors.listen((e) => messages.add(e.message));
    }
    ana.savePantryItem(rice, isNew: true);
    final purchase = purchaseOf([bought('arroz', 3)]);
    ana.closePurchase(purchase);
    await pumpEventQueue();
    ana.voidPurchase(purchase);
    ana.voidPurchase(purchase);
    bia.voidPurchase(purchase);
    await pumpEventQueue();
    expect(messages, isEmpty);
    expect((await pantry()).single.qty, 2);
    expect(await ana.watchPurchases().first, isEmpty);
    final undone = (await ana.watchMovements().first)
        .singleWhere((m) => m.delta < 0);
    expect((undone.delta, undone.type), (-3, MovementType.adjustment));

    for (final repo in [ana, bia, open('ana', 'Ana')]) {
      repo.closePurchase(purchase);
      await pumpEventQueue();
    }
    expect((await pantry()).single.qty, 5);
    final again = (await ana.watchPurchases().first).single;
    ana.voidPurchase(again);
    await pumpEventQueue();
    expect((await pantry()).single.qty, 2);
    expect(await ana.watchPurchases().first, isEmpty);
  });

  test('compras e movimentos vêm do mais novo para o mais antigo', () async {
    for (var i = 0; i < 3; i++) {
      ana.closePurchase(purchaseOf([bought('arroz', 1)],
          id: 'c$i', at: day.add(Duration(days: i))));
    }
    await pumpEventQueue();
    expect((await ana.watchPurchases(limit: 2).first).map((p) => p.id),
        ['c2', 'c1']);
    expect((await ana.watchMovements(limit: 1).first).single.at,
        day.add(const Duration(days: 2)));
    expect((await docs('purchases').get()).size, 3);
  });
}
