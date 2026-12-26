import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/firebase/firebase_house_repository.dart';

import 'fixtures.dart';

/// Counts batches and operations, and can refuse commits like the real rules.
class _SpyFirestore extends FakeFirebaseFirestore {
  final batches = <int>[];
  FirebaseException? refuseWith;

  @override
  WriteBatch batch() => _SpyBatch(this, super.batch());
}

class _SpyBatch implements WriteBatch {
  _SpyBatch(this._db, this._real);
  final _SpyFirestore _db;
  final WriteBatch _real;
  int _ops = 0;

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    _ops++;
    _real.set(document, data, options);
  }

  @override
  void update<T>(DocumentReference<T> document, T data) {
    _ops++;
    _real.update(document, data);
  }

  @override
  void delete(DocumentReference document) {
    _ops++;
    _real.delete(document);
  }

  @override
  Future<void> commit() async {
    if (_db.refuseWith case final error?) throw error;
    _db.batches.add(_ops);
    await _real.commit();
  }
}

void main() {
  late _SpyFirestore db;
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
    db = _SpyFirestore();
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
