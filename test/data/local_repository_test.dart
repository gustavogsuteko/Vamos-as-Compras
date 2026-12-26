import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/local/local_repositories.dart';
import 'package:vamos_as_compras/data/local/local_store.dart';

import 'fixtures.dart';

void main() {
  late LocalBackend backend;
  late HouseRepository repo;

  /// Opens the app again, from what was really written to the device.
  Future<void> reopen() async {
    await backend.store.flush();
    backend = await LocalBackend.open();
    repo = backend.openHouse(localUser).repository;
  }

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    backend = await LocalBackend.open();
    repo = backend.openHouse(localUser).repository;
  });

  test('entra sozinho na casa padrão e explica o que exige Firebase', () async {
    final session = backend.session;
    expect(session.isLocalOnly, isTrue);
    expect((await session.watchUser().first)?.houseId, isNotNull);
    final house = await repo.watchHouse().first;
    expect((house.name, house.city), ('Nossa casa', 'Curitiba'));
    for (final action in [
      session.createInvite,
      () => session.joinHouse('ABCDEFG2'),
      () => session.signIn('a@b.c', '123456'),
    ]) {
      await expectLater(
        action(),
        throwsA(isA<AppFailure>()
            .having((f) => f.message, 'message', contains('Firebase'))),
      );
    }
  });

  test('100 escritas seguidas sem esperar sobrevivem à reabertura', () async {
    for (var i = 0; i < 100; i++) {
      repo.addListItems([listItem('$i')]);
      if (i % 10 == 0) await Future<void>.delayed(Duration.zero);
    }
    await reopen();
    expect(await repo.watchList().first, hasLength(100));
  });

  test('estoque muda por incremento, com movimento registrado', () async {
    repo.savePantryItem(rice, isNew: true);
    // Both calls hold the same stale copy, as two quick taps would.
    repo.movePantry(rice, -0.1, MovementType.withdrawal);
    repo.movePantry(rice, -0.2, MovementType.withdrawal);
    repo.savePantryItem(rice.copyWith(name: 'Arroz integral', qty: 99),
        isNew: false);
    await reopen();
    final item = (await repo.watchPantry().first).single;
    expect((item.name, item.qty), ('Arroz integral', 1.7));
    expect(await repo.watchMovements().first, hasLength(2));
  });

  test('editar só altera os campos mexidos', () async {
    final before = listItem('a');
    repo.addListItems([before]);
    repo.updateListItem(before, before.copyWith(checked: true));
    repo.updateListItem(before, before.copyWith(paidCents: () => 599));
    final item = (await repo.watchList().first).single;
    expect((item.checked, item.paidCents), (true, 599));
    repo.updateListItem(item, item.copyWith(paidCents: () => null));
    expect((await repo.watchList().first).single.paidCents, isNull);
  });

  test('fechar compra duas vezes, mesmo após reabrir, conta uma vez', () async {
    repo.savePantryItem(rice, isNew: true);
    repo.addListItems([listItem('a'), listItem('b')]);
    void close() => repo.closePurchase(
          purchaseOf([
            bought('arroz', 1),
            bought('arroz', 2),
            bought('novo', 3),
            bought(null, 9),
          ]),
          listItemIds: ['a'],
          newPantryItems: const [PantryItem(id: 'novo', name: 'Café')],
        );
    close();
    close();
    await reopen();
    close();
    expect(
      {for (final i in await repo.watchPantry().first) i.name: i.qty},
      {'Arroz': 5, 'Café': 3},
    );
    expect((await repo.watchList().first).map((i) => i.id), ['b']);
    expect(await repo.watchPurchases().first, hasLength(1));
    expect(await repo.watchMovements().first, hasLength(2));
  });

  test('cupom que substitui a compra aplica só a diferença, uma vez', () async {
    final messages = <String>[];
    repo.errors.listen((e) => messages.add(e.message));
    repo.closePurchase(closedFromList);
    void replace([String id = 'cupom']) => repo.closePurchase(
          receiptOfSamePurchase(id),
          newPantryItems: const [PantryItem(id: 'novo', name: 'Café')],
          replaces: closedFromList,
        );
    replace();
    replace();
    expect(messages, isEmpty);
    replace('outro-id');
    await reopen();
    replace();
    expect({for (final i in await repo.watchPantry().first) i.id: i.qty},
        {'arroz': 4, 'cafe': 2, 'feijao': 0, 'novo': 1});
    expect((await repo.watchPurchases().first).map((p) => p.id), ['cupom']);
    expect({
      for (final m in await repo.watchMovements().first)
        if (m.id.startsWith('cupom')) m.pantryItemId: (m.delta, m.type),
    }, replacementMovements);
    expect(await repo.watchMovements().first, hasLength(6));
    expect(messages, [contains('já foi conferida')]);
    expect(() => repo.closePurchase(receiptOfSamePurchase('x')),
        throwsArgumentError);
  });

  test('compra de item apagado recria o item', () async {
    repo.closePurchase(purchaseOf([bought('sumiu', 2, name: 'Feijão')]));
    final item = (await repo.watchPantry().first).single;
    expect((item.name, item.qty), ('Feijão', 2));
  });

  test('avisa os ouvintes a cada mudança; acentos na ordem certa', () async {
    final names = <List<String>>[];
    final sub = repo
        .watchPantry()
        .listen((items) => names.add([for (final i in items) i.name]));
    await pumpEventQueue();
    repo.savePantryItem(const PantryItem(id: '1', name: 'Vinagre'), isNew: true);
    repo.savePantryItem(const PantryItem(id: '2', name: 'Água'), isNew: true);
    await pumpEventQueue();
    expect(names, [
      <String>[],
      ['Vinagre'],
      ['Água', 'Vinagre'],
    ]);
    await sub.cancel();
  });

  test('anular devolve o estoque uma vez e permite salvar de novo', () async {
    repo.savePantryItem(rice, isNew: true);
    final purchase = purchaseOf([bought('arroz', 3)]);
    repo.closePurchase(purchase);
    repo.voidPurchase(purchase);
    repo.voidPurchase(purchase);
    await reopen();
    expect((await repo.watchPantry().first).single.qty, 2);
    expect(await repo.watchPurchases().first, isEmpty);
    repo.closePurchase(purchase);
    repo.closePurchase(purchase);
    expect((await repo.watchPantry().first).single.qty, 5);
    expect(await repo.watchPurchases().first, hasLength(1));
  });

  test('um registro danificado não esconde os outros e gera aviso', () async {
    repo.savePantryItem(rice, isNew: true);
    repo.addListItems([listItem('a')]);
    await backend.store.flush();
    final prefs = await SharedPreferences.getInstance();
    final json = jsonDecode(prefs.getString(LocalStore.storageKey)!) as Map;
    (json['pantry'] as Map)['ruim'] = {'name': 7};
    json['movements'] = 'x';
    final raw = jsonEncode(json);
    await prefs.setString(LocalStore.storageKey, raw);
    backend = await LocalBackend.open();
    repo = backend.openHouse(localUser).repository;
    expect((await repo.watchPantry().first).single.name, 'Arroz');
    expect(await repo.watchList().first, hasLength(1));
    expect((await repo.errors.first).message, contains('2 registros'));
    expect(prefs.getString(LocalStore.corruptedKey), raw);
  });

  test('dados ilegíveis são guardados à parte, não apagados', () async {
    SharedPreferences.setMockInitialValues({LocalStore.storageKey: '{oops'});
    final store = await LocalStore.open();
    expect(store.pantry, isEmpty);
    expect((await store.errors.first).message, contains('danificados'));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(LocalStore.corruptedKey), '{oops');
  });

  test('tudo fica em um único registro JSON', () async {
    repo.savePantryItem(rice, isNew: true);
    await backend.store.flush();
    final prefs = await SharedPreferences.getInstance();
    final json = jsonDecode(prefs.getString(LocalStore.storageKey)!) as Map;
    expect((json['pantry'] as Map).keys, ['arroz']);
  });
}
