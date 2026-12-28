import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/planner.dart';
import 'package:vamos_as_compras/data/firebase/firebase_house_repository.dart';
import 'package:vamos_as_compras/features/list/list_logic.dart';
import 'package:vamos_as_compras/features/receipt/receipt_matcher.dart';

/// Documents a member could write outside the app, or that were stored before
/// the rules refused them. None may stop the others from being read.
void main() {
  const odd = <Object?>[
    5, true, 'x', double.nan, double.infinity, -1e308, 9000000000000000000, //
    <Object?>[1], <String, Object?>{'name': 1},
  ];

  late FakeFirebaseFirestore db;
  late FirebaseHouseRepository repo;
  setUp(() {
    db = FakeFirebaseFirestore();
    repo = FirebaseHouseRepository(
      db: db,
      user: const AppUser(uid: 'a', name: 'Ana', houseId: 'h'),
    );
  });

  test('qualquer campo com qualquer valor ainda abre', () {
    for (final v in odd) {
      final m = {
        for (final k in const [
          'name', 'category', 'unit', 'qty', 'minQty', 'targetQty', 'emoji', //
          'imageUrl', 'imageCredit', 'pantryItemId', 'addedByName', 'checked',
          'checkedByName', 'paidCents', 'createdAt', 'itemName', 'delta',
          'type', 'byUid', 'byName', 'at', 'market', 'items', 'totalCents',
          'source', 'receiptKey', 'replacesId',
        ])
          k: v,
      };
      final line = ListItem.fromMap('i', m);
      rowSignature(line);
      PurchaseItem.fromMap(m).unitCents;
      Purchase.fromMap('i', m);
      final movement = Movement.fromMap('i', m);
      undoneMovementIds([movement]);
      final item = PantryItem.fromMap('i', m);
      for (final n in [item.qty, item.minQty, line.qty, movement.delta]) {
        expect(n.isFinite, isTrue);
      }
      pantryItemFromDoc('i', {'qty': 1, 'backup': v, 'revived': true});
    }
  });

  test('um documento estranho não esconde os bons', () async {
    final house = db.collection('houses').doc('h');
    await house.collection('pantry').doc('ok').set({'name': 'Arroz', 'qty': 2});
    await house.collection('pantry').doc('x').set({'name': 'X', 'emoji': 5});
    await house.collection('list').doc('ok').set({'name': 'Leite', 'qty': 1});
    await house.collection('list').doc('x').set({'name': 'Y', 'category': 5});
    await house.collection('purchases').doc('x').set({
      'at': 9000000000000000,
      'items': [
        1,
        {'name': 'Café', 'qty': 1e-320, 'totalCents': 1},
      ],
    });
    await house.collection('movements').doc('x').set({'at': 9e15, 'delta': 'z'});
    expect(await repo.watchPantry().first, hasLength(2));
    expect(await repo.watchList().first, hasLength(2));
    final purchase = (await repo.watchPurchases().first).single;
    expect(purchase.items.single.unitCents, isNull);
    expect(await repo.watchMovements().first, hasLength(1));
  });

  test('foto só do site de fotos do app', () {
    String? photo(String url) =>
        ListItem.fromMap('i', {'imageUrl': url}).imageUrl;
    const good = 'https://images.openfoodfacts.org/images/a.jpg';
    expect(photo(good), good);
    for (final bad in const [
      'http://images.openfoodfacts.org/a.jpg',
      'https://openfoodfacts.org.exemplo.com/a.jpg',
      'https://exemplo.com/a.jpg',
      'http://192.168.0.1/',
      'https://images.openfoodfacts.org@exemplo.com/a.jpg',
      '%%%',
    ]) {
      expect(photo(bad), isNull, reason: bad);
    }
  });

  test('vínculo impossível com a despensa é ignorado', () {
    for (final id in ['a/b', '..', '__x__', '', 'x' * 201]) {
      expect(PurchaseItem.fromMap({'pantryItemId': id}).pantryItemId, isNull);
    }
  });

  test('nome enorme não trava a conferência do cupom', () {
    final watch = Stopwatch()..start();
    matchTokens('${'1' * 300000}z');
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
  });

  test('o nome exibido vem da conta, não do que o registro diz', () {
    const house = House(id: 'h', name: 'Lar', members: {'a': 'Ana'});
    expect(house.nameOf('a', 'Bia'), 'Ana');
    expect(house.nameOf('saiu', 'Bia'), 'Bia');
    expect(house.nameOf(null, 'Bia'), 'Bia');
  });
}
