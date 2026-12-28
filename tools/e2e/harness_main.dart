// Exposes the real data layer (bootstrap + providers) to Playwright, without
// any screen: window.e2e(command, jsonArgs) returns a promise with JSON.
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/bootstrap.dart';
import 'package:vamos_as_compras/data/providers.dart';

@JS('e2e')
external set _e2e(JSFunction f);

typedef Json = Map<String, Object?>;

Future<void> main() async {
  final container = ProviderContainer(
    overrides: [backendProvider.overrideWithValue(await bootstrap())],
  );
  final errors = <String>[];
  for (final p in [
    currentUserProvider,
    houseProvider,
    pantryProvider,
    listProvider,
    purchasesProvider,
    movementsProvider,
    pendingWritesProvider,
  ]) {
    container.listen(p, (_, _) {}, onError: (_, _) {});
  }
  container.listen(errorsProvider, (_, next) {
    if (next.value case final e?) errors.add(e.message);
  }, onError: (_, _) {});

  _e2e = ((String command, String args) {
    Future<JSString> run() async {
      try {
        final result = await _run(
            container, errors, command, jsonDecode(args) as Json);
        return jsonEncode({'ok': result}).toJS;
      } catch (e) {
        return jsonEncode({'error': '$e'}).toJS;
      }
    }

    return run().toJS;
  }).toJS;
  runApp(const SizedBox());
}

Json _withId(String id, Json m) => {'id': id, ...m};
List<Json> _maps(Object? v) => [for (final m in v! as List) m as Json];

Future<Object?> _run(
  ProviderContainer c,
  List<String> errors,
  String command,
  Json a,
) async {
  final session = c.read(sessionRepositoryProvider);
  HouseRepository repo() => c.read(houseRepositoryProvider);
  PantryItem pantry(Object? id) =>
      c.read(pantryProvider).value!.firstWhere((i) => i.id == id);

  switch (command) {
    case 'signUp':
      await session.signUp(a['name']! as String, a['email']! as String,
          a['password']! as String);
    case 'signIn':
      await session.signIn(a['email']! as String, a['password']! as String);
    case 'signOut':
      await session.signOut();
    case 'createHouse':
      await session.createHouse(a['name']! as String);
    case 'createInvite':
      return session.createInvite();
    case 'joinHouse':
      await session.joinHouse(a['code']! as String);
    case 'cancelInvite':
      await session.cancelInvite();
    case 'removeMember':
      await session.removeMember(a['uid']! as String);
    case 'leaveHouse':
      await session.leaveHouse();
    case 'state':
      final user = c.read(currentUserProvider);
      final house = c.read(houseProvider);
      final ready = house.hasValue;
      return {
        'user': user.value == null
            ? null
            : {
                'uid': user.value!.uid,
                'name': user.value!.name,
                'houseId': user.value!.houseId,
              },
        'members': house.value?.members,
        'pantry': !ready
            ? null
            : c
                .read(pantryProvider)
                .value
                ?.map((i) => _withId(i.id, i.toMap()))
                .toList(),
        'list': c
            .read(listProvider)
            .value
            ?.map((i) => _withId(i.id, i.toMap()))
            .toList(),
        'purchases': c.read(purchasesProvider).value?.map((p) => p.id).toList(),
        'movements': c
            .read(movementsProvider)
            .value
            ?.map((m) => _withId(m.id, m.toMap()))
            .toList(),
        'pending': c.read(pendingWritesProvider).value,
        'errors': errors,
      };
    case 'savePantry':
      repo().savePantryItem(PantryItem.fromMap(a['id']! as String, a),
          isNew: a['isNew'] as bool? ?? true);
    case 'deletePantry':
      repo().deletePantryItem(a['id']! as String);
    case 'withdraw':
      for (var i = 0; i < ((a['times'] as num?) ?? 1); i++) {
        repo().movePantry(pantry(a['id']), -(a['qty']! as num).toDouble(),
            MovementType.withdrawal);
      }
    case 'addList':
      repo().addListItems([
        for (final m in _maps(a['items']))
          ListItem.fromMap(m['id']! as String,
              {'createdAt': DateTime.now().millisecondsSinceEpoch, ...m}),
      ]);
    case 'check':
      final before =
          c.read(listProvider).value!.firstWhere((i) => i.id == a['id']);
      repo().updateListItem(
        before,
        before.copyWith(
          checked: true,
          checkedByName: () => c.read(currentUserProvider).value!.name,
          paidCents: () => (a['paidCents'] as num?)?.toInt(),
        ),
      );
    case 'setQty':
      final before =
          c.read(listProvider).value!.firstWhere((i) => i.id == a['id']);
      repo().updateListItem(
          before, before.copyWith(qty: (a['qty']! as num).toDouble()));
    case 'removeList':
      repo().removeListItems([...(a['ids']! as List).cast()]);
    case 'voidPurchase':
      repo().voidPurchase(c
          .read(purchasesProvider)
          .value!
          .firstWhere((p) => p.id == a['id']));
    case 'closePurchase':
      final replacesId = a['replacesId'] as String?;
      final items = [
        for (final m in _maps(a['items'])) PurchaseItem.fromMap(m),
      ];
      repo().closePurchase(
        Purchase(
          id: a['id']! as String,
          market: 'Mercado',
          at: DateTime.now(),
          items: items,
          totalCents: items.fold(0, (sum, i) => sum + (i.totalCents ?? 0)),
          source: PurchaseSource.list,
          byName: c.read(currentUserProvider).value!.name,
          replacesId: replacesId,
        ),
        replaces: replacesId == null
            ? null
            : c
                .read(purchasesProvider)
                .value!
                .firstWhere((p) => p.id == replacesId),
        listItemIds: [...(a['listItemIds'] as List? ?? const []).cast()],
        newPantryItems: [
          for (final m in _maps(a['newItems'] ?? const []))
            PantryItem.fromMap(m['id']! as String, m),
        ],
      );
    default:
      throw ArgumentError(command);
  }
  return true;
}
