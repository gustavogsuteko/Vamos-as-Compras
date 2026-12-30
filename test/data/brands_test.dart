import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vamos_as_compras/core/brands.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/firebase/firebase_house_repository.dart';
import 'package:vamos_as_compras/data/local/local_repositories.dart';
import 'package:vamos_as_compras/features/list/list_logic.dart';

void main() {
  const rice = PantryItem(
    id: 'arroz',
    name: 'Arroz',
    qty: 2,
    brand: 'Camil',
    preferredBrand: 'Tio João',
  );
  ListItem line({String? brand}) => ListItem(
    id: 'l',
    name: 'Arroz',
    pantryItemId: 'arroz',
    createdAt: DateTime(2026),
    checked: true,
    brand: brand,
  );
  Purchase close(ListItem l, PantryItem p, {String id = 'c'}) {
    final built = Closing([l], [p])
        .build(
          market: '',
          totalCents: 0,
          byName: '',
          at: DateTime(2026),
          createInPantry: const {},
        )
        .purchase;
    return Purchase.fromMap(id, built.toMap());
  }

  test('o que a lista mostra', () {
    expect(brandNote(line(), rice), 'Tio João · em casa há Camil');
    expect(brandNote(line(), rice.copyWith(qty: 0)), 'Tio João');
    expect(brandNote(line(brand: 'camil'), rice), 'camil');
    expect(brandNote(line(brand: ''), rice), 'em casa há Camil');
    expect(brandNote(line(), null), '');
    expect(brandNote(line(), const PantryItem(id: 'x', name: 'X')), '');
  });

  test('marca reconhecida no texto do cupom', () {
    expect(brandIn('ARROZ TIO JOAO T1 5KG', ['Camil', 'Tio João']), 'Tio João');
    expect(brandIn('ARROZ T1 5KG', ['Camil', '']), isNull);
  });

  Future<void> check(HouseRepository repo) async {
    Future<PantryItem> now() async {
      await pumpEventQueue();
      return (await repo.watchPantry().first).single;
    }

    repo.savePantryItem(rice, isNew: true);
    expect((await now()).brand, 'Camil');

    // Ticked without a word about the brand: it is the preferred one.
    repo.closePurchase(close(line(), await now()));
    expect((await now()).brand, 'Camil, Tio João');
    expect((await repo.watchPurchases().first).single.items.single.brand,
        'Tio João');

    // Undoing a purchase or buying an unknown brand leaves it as it is.
    repo.voidPurchase((await repo.watchPurchases().first).single);
    expect((await now()).brand, 'Camil, Tio João');
    repo.closePurchase(close(line(brand: ''), await now(), id: 'd'));
    expect((await now()).brand, 'Camil, Tio João');

    // Nothing left: only what arrived.
    final item = await now();
    repo.movePantry(item, -item.qty, MovementType.withdrawal);
    repo.closePurchase(close(line(brand: 'Prato Fino'), await now(), id: 'e'));
    expect((await now()).brand, 'Prato Fino');

    repo.savePantryItem((await now()).copyWith(brand: () => null),
        isNew: false);
    final cleared = await now();
    expect((cleared.brand, cleared.preferredBrand), (null, 'Tio João'));
  }

  test('fechar a compra atualiza a marca: modo local', () async {
    SharedPreferences.setMockInitialValues({});
    final backend = await LocalBackend.open();
    await check(backend.openHouse(localUser).repository);
  });

  test('fechar a compra atualiza a marca: Firebase', () async {
    final repo = FirebaseHouseRepository(
      db: FakeFirebaseFirestore(),
      user: const AppUser(uid: 'a', name: 'Ana', houseId: 'h'),
    );
    final sub = repo.watchPantry().listen((_) {});
    await check(repo);
    await sub.cancel();
  });

  test('sem marca, nada de novo é gravado', () {
    const item = PantryItem(id: 'x', name: 'X');
    expect(item.toMap().keys, isNot(contains('brand')));
    expect(item.toMap().keys, isNot(contains('preferredBrand')));
    expect(
      ListItem(id: 'x', name: 'X', createdAt: DateTime(2026)).toMap().keys,
      isNot(contains('brand')),
    );
  });
}
