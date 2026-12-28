/// Two people on the same list. One phone is the whole app, the other is its
/// data layer; both write to the same fake server (always online).
library;

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vamos_as_compras/app.dart';
import 'package:vamos_as_compras/core/catalog.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/backend.dart';
import 'package:vamos_as_compras/data/firebase/firebase_house_repository.dart';
import 'package:vamos_as_compras/data/providers.dart';
import 'package:vamos_as_compras/features/list/list_logic.dart';

import '../features/list/app_harness.dart' show item;

class _Session implements SessionRepository {
  _Session(this.user);
  final AppUser user;
  @override
  bool get isLocalOnly => false;
  @override
  Stream<AppUser?> watchUser() => Stream.value(user);
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

class _Phone implements Backend {
  _Phone(this.db, this.user) : session = _Session(user);
  final FakeFirebaseFirestore db;
  final AppUser user;
  @override
  final SessionRepository session;
  late final repo = FirebaseHouseRepository(db: db, user: user);
  @override
  OpenedHouse openHouse(AppUser user) => (repository: repo, close: () {});
}

void main() {
  testWidgets('os dois marcam, um fecha, e tudo conta uma vez só', (t) async {
    SharedPreferences.setMockInitialValues({'prefs.askPrice': false});
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(393, 852);
    addTearDown(t.view.reset);

    final db = FakeFirebaseFirestore();
    await db.collection('houses').doc('h').set({
      'name': 'Casa',
      'city': 'Curitiba',
      'memberIds': ['g', 'h'],
      'members': {'g': 'Pessoa 1', 'h': 'Pessoa 2'},
    });
    final other = _Phone(
      db,
      const AppUser(uid: 'g', name: 'Pessoa 1', houseId: 'h'),
    ).repo;
    final mine = _Phone(
      db,
      const AppUser(uid: 'h', name: 'Pessoa 2', houseId: 'h'),
    );
    other
      ..savePantryItem(
        const PantryItem(id: 'p', name: 'Leite', qty: 5),
        isNew: true,
      )
      ..addListItems([
        item('a', 'Leite', qty: 2, pantryId: 'p'),
        item('b', 'Vela'),
        item('c', 'Prego'),
      ]);

    await t.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(mine),
          catalogProvider.overrideWith((ref) async => const Catalog([])),
        ],
        child: const App(),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Ir às compras'));
    await t.pumpAndSettle();

    // The other phone checks and prices the milk; it shows up here.
    final milk = item('a', 'Leite', qty: 2, pantryId: 'p');
    other.updateListItem(
      milk,
      milk.copyWith(
        checked: true,
        checkedByName: () => 'Pessoa 1',
        paidCents: () => 998,
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Pessoa 1'), findsOneWidget);
    expect(find.text('1 de 3'), findsOneWidget);

    // Here the candle goes in, without touching the milk's price.
    await t.tap(find.text('Vela'));
    await t.pumpAndSettle(const Duration(seconds: 7));
    expect(find.text('2 de 3 · 1 sem preço'), findsOneWidget);

    // Meanwhile someone at home takes 1 out: stock must not be overwritten.
    other.movePantry(
      const PantryItem(id: 'p', name: 'Leite', qty: 5),
      -1,
      MovementType.withdrawal,
    );
    final seenByOther = [
      for (final i in (await db.collection('houses/h/list').get()).docs)
        ListItem.fromMap(i.id, i.data()),
    ].where((i) => i.checked).toList();

    await t.tap(find.byKey(const Key('shopping-finish')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('checkout-save')));
    await t.pumpAndSettle(const Duration(seconds: 7));

    // The other phone closes the very same trip from its own screen.
    final again = Closing(seenByOther, const [
      PantryItem(id: 'p', name: 'Leite'),
    ]).build(
      market: 'Condor',
      totalCents: 998,
      byName: 'Pessoa 1',
      at: DateTime.now(),
      createInPantry: const {'b'},
    );
    final saved = await db.collection('houses/h/purchases').get();
    expect(saved.docs.single.id, again.purchase.id);
    other.closePurchase(again.purchase, listItemIds: again.listItemIds);
    await t.pumpAndSettle();

    expect((await db.collection('houses/h/purchases').get()).docs, hasLength(1));
    final stock = await db.doc('houses/h/pantry/p').get();
    expect(stock.data()!['qty'], 6, reason: '5 - 1 + 2');
    expect(find.text('Prego'), findsOneWidget);
    expect(find.text('Leite'), findsNothing);

    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 10));
  });
}
