import 'package:uuid/uuid.dart';

import '../../core/brands.dart';
import '../../core/models.dart';
import '../../core/repositories.dart';
import '../backend.dart';
import '../shared.dart';
import 'local_store.dart';

const localUser = AppUser(uid: 'local', name: 'Você', houseId: 'local');

class LocalBackend implements Backend {
  LocalBackend(this.store) : session = LocalSessionRepository(store);

  static Future<LocalBackend> open() async =>
      LocalBackend(await LocalStore.open());

  final LocalStore store;

  @override
  final SessionRepository session;

  @override
  OpenedHouse openHouse(AppUser user) =>
      (repository: LocalHouseRepository(store, user), close: () {});
}

/// No account in local mode: always "signed in" to the default house.
class LocalSessionRepository implements SessionRepository {
  LocalSessionRepository(this._store);
  final LocalStore _store;

  @override
  bool get isLocalOnly => true;

  @override
  Stream<AppUser?> watchUser() => Stream.value(localUser);

  @override
  Future<void> createHouse(String name, {String city = 'Curitiba'}) async {
    _store.mutate({LocalSection.house}, () {
      if (name.trim().isNotEmpty) _store.houseName = name.trim();
      _store.houseCity = city;
    });
    await _store.flush();
  }

  Future<Never> _needsFirebase() async =>
      throw const AppFailure(localOnlyMessage);

  @override
  Future<void> signIn(String email, String password) => _needsFirebase();
  @override
  Future<void> signUp(String name, String email, String password) =>
      _needsFirebase();
  @override
  Future<void> resetPassword(String email) => _needsFirebase();
  @override
  Future<void> signOut() => _needsFirebase();
  @override
  Future<String> createInvite() => _needsFirebase();
  @override
  Future<void> cancelInvite() => _needsFirebase();
  @override
  Future<void> joinHouse(String code) => _needsFirebase();
  @override
  Future<void> removeMember(String uid) => _needsFirebase();
  @override
  Future<void> leaveHouse() => _needsFirebase();
}

class LocalHouseRepository implements HouseRepository {
  LocalHouseRepository(this._store, this._user);
  final LocalStore _store;
  final AppUser _user;

  @override
  Stream<House> watchHouse() => _store.watch(
        LocalSection.house,
        () => House(
          id: _user.houseId ?? 'local',
          name: _store.houseName,
          city: _store.houseCity,
          members: {_user.uid: _user.name},
        ),
      );

  @override
  Stream<List<PantryItem>> watchPantry() => _store.watch(
      LocalSection.pantry, () => sortedPantry(_store.pantry.values));

  @override
  Stream<List<ListItem>> watchList() =>
      _store.watch(LocalSection.list, () => sortedList(_store.list.values));

  @override
  Stream<List<Purchase>> watchPurchases({int limit = 100}) => _store.watch(
        LocalSection.purchases,
        () => visiblePurchases(_store.purchases.values, limit),
      );

  @override
  Stream<List<Movement>> watchMovements({int limit = 500}) => _store.watch(
        LocalSection.movements,
        () => (_store.movements.values.toList()
              ..sort((a, b) => b.at.compareTo(a.at)))
            .take(limit)
            .toList(),
      );

  /// There is no server here: "pending" means not yet written to the device.
  @override
  Stream<bool> watchPendingWrites() => Stream.multi((out) {
        out.add(_store.isSaving);
        final sub = _store.saving.listen(out.add);
        out.onCancel = sub.cancel;
      });

  @override
  Stream<AppFailure> get errors => _store.errors;

  @override
  String newId() => const Uuid().v4();

  @override
  void savePantryItem(PantryItem item, {required bool isNew}) {
    final current = _store.pantry[item.id];
    if (!isNew && current == null) return;
    _store.mutate({LocalSection.pantry}, () {
      _store.pantry[item.id] = isNew ? item : item.copyWith(qty: current!.qty);
    });
  }

  @override
  void deletePantryItem(String id) => _store.mutate(
      {LocalSection.pantry}, () => _store.pantry.remove(id));

  void _record(String id, String itemId, String name, double delta,
      MovementType type, DateTime at) {
    _store.movements[id] = Movement(
      id: id,
      pantryItemId: itemId,
      itemName: name,
      delta: delta,
      type: type,
      byUid: _user.uid,
      byName: _user.name,
      at: at,
    );
  }

  @override
  void movePantry(PantryItem item, double delta, MovementType type) {
    if (delta == 0) return;
    _store.mutate({LocalSection.pantry, LocalSection.movements}, () {
      final current = _store.pantry[item.id];
      if (current != null) {
        _store.pantry[item.id] =
            current.copyWith(qty: roundQty(current.qty + delta));
      }
      _record(newId(), item.id, item.name, delta, type, DateTime.now());
    });
  }

  @override
  void addListItems(List<ListItem> items) {
    if (items.isEmpty) return;
    _store.mutate({LocalSection.list}, () {
      for (final i in items) {
        _store.list[i.id] = i;
      }
    });
  }

  @override
  void updateListItem(ListItem before, ListItem after) {
    final current = _store.list[after.id];
    if (current == null) return;
    final old = before.toMap();
    final changed = after.toMap()..removeWhere((k, v) => old[k] == v);
    if (changed.isEmpty) return;
    _store.mutate({LocalSection.list}, () {
      _store.list[after.id] =
          ListItem.fromMap(after.id, {...current.toMap(), ...changed});
    });
  }

  @override
  void removeListItems(List<String> ids) {
    if (ids.isEmpty) return;
    _store.mutate({LocalSection.list}, () => ids.forEach(_store.list.remove));
  }

  @override
  void closePurchase(
    Purchase purchase, {
    List<String> listItemIds = const [],
    List<PantryItem> newPantryItems = const [],
    Purchase? replaces,
  }) {
    final changes = stockChanges(purchase, replaces);
    while (_store.purchases.containsKey(voidIdOf(purchase.id))) {
      purchase = withNextId(purchase);
    }
    if (_store.purchases.containsKey(purchase.id)) return;
    if (replaces != null &&
        _store.purchases.values.any((p) => p.replacesId == replaces.id)) {
      _store.report(alreadyReplacedFailure());
      return;
    }
    _store.mutate({
      LocalSection.pantry,
      LocalSection.list,
      LocalSection.purchases,
      LocalSection.movements,
    }, () {
      _store.purchases[purchase.id] = purchase;
      for (final item in newPantryItems) {
        _store.pantry.putIfAbsent(item.id, () => item);
      }
      changes.forEach((id, change) {
        final (:qty, :line) = change;
        final known = _store.pantry[id];
        // A deleted item comes back when bought, not when corrected down.
        if (known != null || qty > 0) {
          final item = known ??
              PantryItem(
                id: id,
                name: line.name,
                unit: line.unit,
                category: line.category,
              );
          _store.pantry[id] = item.copyWith(
            qty: roundQty(item.qty + qty),
            brand: qty <= 0
                ? null
                : () => brandAfterBuying(
                      atHome: item.brand,
                      qtyBefore: item.qty,
                      bought: boughtBrand(purchase, id),
                    ),
          );
        }
        _record(purchaseMovementId(purchase.id, id), id,
            known?.name ?? line.name, qty, purchaseMovementType(qty),
            purchase.at);
      });
      listItemIds.forEach(_store.list.remove);
    });
  }

  @override
  void voidPurchase(Purchase purchase) =>
      closePurchase(voidingPurchase(purchase, _user.name), replaces: purchase);
}
