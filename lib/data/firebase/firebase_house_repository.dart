import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

import '../../core/brands.dart';
import '../../core/models.dart';
import '../../core/repositories.dart';
import '../shared.dart';
import 'firebase_failures.dart';

typedef _Json = Map<String, dynamic>;

/// Firestore accepts at most 500 operations in a batch.
const maxBatchOps = 500;

/// Pantry field with the item's last known details. Stock changes write it next
/// to the increment, so that if the other phone deleted the item meanwhile the
/// product comes back with its name instead of the purchase being lost. While
/// the item exists it is ignored, so it never undoes an edit.
const _backup = 'backup';

/// Set whenever stock is added. Tells a deleted item that was bought again,
/// which must stay visible even at zero, from the leftover of a withdrawal.
const _revived = 'revived';

/// List field with the id of the purchase that closed the item. Closed items
/// stay stored (hidden) for a while so that the rules can refuse closing them
/// again from a phone that had not yet heard of the first closing.
const _closedBy = 'closedBy';
const _closedAt = 'closedAt';

/// The rules only let a closed item be erased after 30 days; the extra day
/// covers a phone with a fast clock.
const closedItemsKeptFor = Duration(days: 31);

/// Null for the leftover of a withdrawal from an already deleted item.
PantryItem? pantryItemFromDoc(String id, Map<String, dynamic> data) {
  final deleted = data['name'] == null;
  final item = PantryItem.fromMap(id, {
    if (deleted)
      if (data[_backup] case final Map<Object?, Object?> backup)
        ...backup.cast<String, Object?>(),
    ...data,
  });
  if (deleted && data[_revived] != true) return null;
  return item.copyWith(qty: roundQty(item.qty));
}

class FirebaseHouseRepository implements HouseRepository {
  FirebaseHouseRepository({
    required FirebaseFirestore db,
    required AppUser user,
  })  : _db = db,
        _user = user,
        _house = db.collection('houses').doc(user.houseId!);

  final FirebaseFirestore _db;
  final AppUser _user;
  final DocumentReference<_Json> _house;

  final _errors = StreamController<AppFailure>.broadcast();
  final _inFlightChanges = StreamController<void>.broadcast(sync: true);
  int _inFlight = 0;
  (String, DateTime)? _lastError;

  final _closedPurchases = <String>{};
  Map<String, PantryItem> _lastPantry = const {};

  /// From the last list snapshot, except [_seenListItems], which accumulates.
  Map<String, String> _closedItems = const {};
  Map<String, double> _listQty = const {};
  final _seenListItems = <String>{};

  /// Quantities changed here and not yet seen in a snapshot.
  final _qtyEdits = <String, ({double from, double to})>{};
  bool _cleanedList = false;

  CollectionReference<_Json> get _pantry => _house.collection('pantry');
  CollectionReference<_Json> get _list => _house.collection('list');
  CollectionReference<_Json> get _purchases => _house.collection('purchases');

  /// One create-only document per superseded purchase, named after it: two
  /// phones cannot both replace the same purchase, even with different ids.
  CollectionReference<_Json> get _replaced => _house.collection('replaced');
  CollectionReference<_Json> get _movements => _house.collection('movements');

  void dispose() {
    _errors.close();
    _inFlightChanges.close();
  }

  // ---------------------------------------------------------------- Reading

  @override
  Stream<House> watchHouse() =>
      _house.snapshots().where((doc) => doc.exists).map((doc) {
        final data = doc.data()!;
        final ids = data['memberIds'];
        final until = data['inviteUntil'];
        return House(
          id: doc.id,
          name: data['name'] as String? ?? '',
          city: data['city'] as String? ?? 'Curitiba',
          members: Map<String, String>.from(data['members'] as Map? ?? {}),
          ownerId: ids is List && ids.isNotEmpty ? ids.first as String? : null,
          inviteCode: data['inviteCode'] as String?,
          inviteUntil: until is Timestamp ? until.toDate() : null,
        );
      });

  @override
  Stream<List<PantryItem>> watchPantry() => _pantry.snapshots().map((snap) {
        final items = [
          for (final doc in snap.docs) ?pantryItemFromDoc(doc.id, doc.data()),
        ];
        _lastPantry = {for (final i in items) i.id: i};
        return sortedPantry(items);
      });

  @override
  Stream<List<ListItem>> watchList() => _list.snapshots().map((snap) {
        final open = <ListItem>[];
        final closed = <String, String>{};
        final quantities = <String, double>{};
        for (final doc in snap.docs) {
          final data = doc.data();
          _seenListItems.add(doc.id);
          if (data[_closedBy] case final String purchaseId) {
            closed[doc.id] = purchaseId;
            continue;
          }
          final item = ListItem.fromMap(doc.id, data);
          final qty = quantities[doc.id] = roundQty(item.qty);
          // Two phones reducing at once may end below zero.
          open.add(item.copyWith(qty: qty > 0 ? qty : 1));
        }
        _closedItems = closed;
        _listQty = quantities;
        _qtyEdits.clear();
        _eraseOldClosedItems(snap);
        return sortedList(open);
      });

  void _eraseOldClosedItems(QuerySnapshot<_Json> snap) {
    if (_cleanedList || snap.metadata.isFromCache) return;
    _cleanedList = true;
    final limit = DateTime.now().subtract(closedItemsKeptFor);
    final old = snap.docs.where((d) {
      final at = d.data()[_closedAt];
      return at is Timestamp && at.toDate().isBefore(limit);
    }).take(maxBatchOps);
    if (old.isEmpty) return;
    final batch = _db.batch();
    for (final d in old) {
      batch.delete(d.reference);
    }
    // Only housekeeping: if refused, the next session tries again.
    batch.commit().ignore();
  }

  Query<_Json> _newest(CollectionReference<_Json> c, int limit) =>
      c.orderBy('at', descending: true).limit(limit);

  /// Superseded purchases also come in the query, so it asks for more: enough
  /// even if every purchase had been replaced, plus some slack because a
  /// receipt may be dated earlier than the purchase it replaces.
  Query<_Json> _purchasesQuery(int limit) =>
      _newest(_purchases, limit * 2 + 20);

  @override
  Stream<List<Purchase>> watchPurchases({int limit = 100}) =>
      _purchasesQuery(limit).snapshots().map((snap) => visiblePurchases([
            for (final d in snap.docs) Purchase.fromMap(d.id, d.data()),
          ], limit));

  @override
  Stream<List<Movement>> watchMovements({int limit = 500}) =>
      _newest(_movements, limit).snapshots().map((snap) =>
          [for (final d in snap.docs) Movement.fromMap(d.id, d.data())]);

  /// Snapshot metadata covers writes made before the app was reopened, but not
  /// deletions (the document is simply gone); those are covered by the count of
  /// unconfirmed writes. Movements always travel with a pantry change.
  @override
  Stream<bool> watchPendingWrites() => Stream.multi((out) {
        final pending = <int, bool>{};
        bool? last;
        void emit() {
          final now = _inFlight > 0 || pending.containsValue(true);
          if (now != last) out.add(last = now);
        }

        final queries = <Query<_Json>>[
          _pantry,
          _list,
          _purchasesQuery(100), // Same query as the screens: read once.
        ];
        final subs = <StreamSubscription<Object?>>[
          for (final (i, query) in queries.indexed)
            query.snapshots(includeMetadataChanges: true).listen((snap) {
              pending[i] = snap.metadata.hasPendingWrites;
              emit();
            }, onError: (_) {}), // The data streams already report it.
          _inFlightChanges.stream.listen((_) => emit()),
        ];
        emit();
        out.onCancel = () => Future.wait([for (final s in subs) s.cancel()]);
      });

  @override
  Stream<AppFailure> get errors => _errors.stream;

  @override
  String newId() => const Uuid().v4();

  // ---------------------------------------------------------------- Writing

  /// Sends without making the caller wait. The SDK applies the write locally
  /// right away; the future only completes when the server answers.
  Future<void> _send(Future<void> Function() write) async {
    _inFlight++;
    if (!_inFlightChanges.isClosed) _inFlightChanges.add(null);
    try {
      await write();
    } catch (e) {
      _report(writeFailure(e));
    } finally {
      _inFlight--;
      if (!_inFlightChanges.isClosed) _inFlightChanges.add(null);
    }
  }

  /// Coming back online can refuse dozens of queued edits at once for the same
  /// reason; one message is enough.
  void _report(AppFailure failure) {
    final now = DateTime.now();
    final last = _lastError;
    if (_errors.isClosed ||
        last != null &&
            last.$1 == failure.message &&
            now.difference(last.$2) < const Duration(seconds: 3)) {
      return;
    }
    _lastError = (failure.message, now);
    _errors.add(failure);
  }

  /// Updates an existing document. The security rules run before the existence
  /// check, so updating a deleted document comes back as "permission denied".
  Future<void> _update(DocumentReference<_Json> doc, _Json data) async {
    try {
      await doc.update(data);
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        final current = await _get(doc, Source.server);
        if (current?.exists == false) {
          throw FirebaseException(plugin: e.plugin, code: 'not-found');
        }
        if (current?.data()?[_closedBy] != null) {
          throw const AppFailure(
            'Esse item já entrou em uma compra fechada no outro celular, então '
            'a alteração não valeu.',
          );
        }
      }
      rethrow;
    }
  }

  /// Adding back or removing an item that the other phone has just closed is
  /// refused, and there is nothing to tell: it was bought. These go one by one
  /// so that such an item does not hold back the others.
  void _sendUnlessClosed(
          DocumentReference<_Json> item, Future<void> Function() write) =>
      _send(() async {
        try {
          await write();
        } on FirebaseException catch (e) {
          if (e.code != 'permission-denied') rethrow;
          final current = await _get(item, Source.server);
          if (current?.data()?[_closedBy] == null) rethrow;
        }
      });

  void _sendInChunks<T>(List<T> items, void Function(WriteBatch, T) add) {
    for (var start = 0; start < items.length; start += maxBatchOps) {
      final batch = _db.batch();
      items.skip(start).take(maxBatchOps).forEach((i) => add(batch, i));
      _send(batch.commit);
    }
  }

  static _Json _details(PantryItem item) =>
      withinLimits(item.toMap())..remove('qty');

  _Json _movement(String itemId, String name, double delta, MovementType type,
          DateTime at) =>
      withinLimits(Movement(
        id: '',
        pantryItemId: itemId,
        itemName: name,
        delta: delta,
        type: type,
        byUid: _user.uid,
        byName: _user.name,
        at: at,
      ).toMap());

  @override
  void savePantryItem(PantryItem item, {required bool isNew}) {
    final doc = _pantry.doc(item.id);
    _send(() =>
        isNew
        ? doc.set(withinLimits(item.toMap()))
        : _update(doc, {
            // Absent from the map when empty, so clearing must be explicit.
            'brand': FieldValue.delete(),
            'preferredBrand': FieldValue.delete(),
            ..._details(item),
          }));
  }

  @override
  void deletePantryItem(String id) => _send(_pantry.doc(id).delete);

  @override
  void movePantry(PantryItem item, double delta, MovementType type) {
    if (delta == 0) return;
    final batch = _db.batch()
      ..set(
        _pantry.doc(item.id),
        {
          'qty': FieldValue.increment(delta),
          _backup: _details(item),
          if (delta > 0) _revived: true,
        },
        SetOptions(merge: true),
      )
      ..set(_movements.doc(newId()),
          _movement(item.id, item.name, delta, type, DateTime.now()));
    _send(batch.commit);
  }

  @override
  void addListItems(List<ListItem> items) {
    final fresh = <ListItem>[];
    for (final item in items) {
      if (_seenListItems.add(item.id)) {
        fresh.add(item);
      } else {
        final doc = _list.doc(item.id); // Undoing a removal.
        _sendUnlessClosed(doc, () => doc.set(withinLimits(item.toMap())));
      }
    }
    _sendInChunks(fresh,
        (batch, i) => batch.set(_list.doc(i.id), withinLimits(i.toMap())));
  }

  @override
  void updateListItem(ListItem before, ListItem after) {
    final old = before.toMap();
    final changed = after.toMap()..removeWhere((k, v) => old[k] == v);
    if (changed.isEmpty) return;
    final data = withinLimits(changed);
    // The difference, so that both phones' changes add up. Not when the unit
    // changed (3 kg to 2 un), nor over a stored quantity that is not shown.
    if (changed.containsKey('qty') &&
        !changed.containsKey('unit') &&
        (_listQty[after.id] ?? before.qty) > 0) {
      // A second quick tap may still carry the [before] of the first one.
      final last = _qtyEdits[after.id];
      final base = last != null && last.from == before.qty ? last.to : before.qty;
      _qtyEdits[after.id] = (from: before.qty, to: after.qty);
      data['qty'] = FieldValue.increment(roundQty(after.qty - base));
    }
    _send(() => _update(_list.doc(after.id), data));
  }

  @override
  void removeListItems(List<String> ids) {
    for (final id in ids) {
      _sendUnlessClosed(_list.doc(id), _list.doc(id).delete);
    }
  }

  @override
  void closePurchase(
    Purchase purchase, {
    List<String> listItemIds = const [],
    List<PantryItem> newPantryItems = const [],
    Purchase? replaces,
  }) {
    final changes = stockChanges(purchase, replaces);
    if (!_closedPurchases.add(purchase.id)) return;
    _send(() async {
      try {
        await _commitPurchase(purchase, changes, listItemIds, newPantryItems);
      } catch (_) {
        _closedPurchases.remove(purchase.id); // Lets the user try again.
        rethrow;
      }
    });
  }

  @override
  void voidPurchase(Purchase purchase) {
    _closedPurchases.remove(purchase.id); // It may be saved again.
    closePurchase(voidingPurchase(purchase, _user.name), replaces: purchase);
  }

  /// Null when it could not be read (cache miss, offline, no access).
  Future<DocumentSnapshot<_Json>?> _get(
      DocumentReference<_Json> doc, Source source) async {
    try {
      return await doc
          .get(GetOptions(source: source))
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
  }

  Future<bool> _exists(DocumentReference<_Json> doc, Source source) async =>
      (await _get(doc, source))?.exists ?? false;

  _Json _closing(String purchaseId) =>
      {_closedBy: purchaseId, _closedAt: FieldValue.serverTimestamp()};

  static AppFailure _alreadyClosedFailure() => AppFailure(
        'Parte desta compra já tinha sido fechada no outro celular. Nada foi '
        'somado de novo. Confira os itens que continuam marcados na lista e '
        'feche a compra deles.',
      );

  Future<void> _commitPurchase(
    Purchase purchase,
    Map<String, StockChange> changes,
    List<String> listItemIds,
    List<PantryItem> newPantryItems,
  ) async {
    while (await _exists(
        _purchases.doc(voidIdOf(purchase.id)), Source.cache)) {
      purchase = withNextId(purchase);
    }
    final purchaseDoc = _purchases.doc(purchase.id);
    // Repeated after the app was reopened, possibly offline.
    if (await _exists(purchaseDoc, Source.cache)) return;

    final replacesId = purchase.replacesId;
    final replacedDoc = replacesId == null ? null : _replaced.doc(replacesId);
    if (replacedDoc != null && await _exists(replacedDoc, Source.cache)) {
      throw alreadyReplacedFailure();
    }
    if (listItemIds.any(_closedItems.containsKey)) {
      throw _alreadyClosedFailure();
    }

    final created = {for (final i in newPantryItems) i.id: i};
    final batch = _db.batch()..set(purchaseDoc, _purchaseData(purchase));
    var ops = 1;
    if (replacedDoc != null) {
      batch.set(replacedDoc, {'purchaseId': purchase.id});
      ops++;
    }

    // One operation per pantry item, even when it is created here, to keep a
    // 150-item purchase inside a single batch.
    for (final id in {...created.keys, ...changes.keys}) {
      final item = created[id];
      final entry = changes[id];
      final line = entry?.line;
      final qty = (item?.qty ?? 0) + (entry?.qty ?? 0);
      final known = _lastPantry[id];
      final before = item ?? known;
      final brand = qty <= 0
          ? null
          : brandAfterBuying(
              atHome: before?.brand,
              qtyBefore: before?.qty ?? 0,
              bought: boughtBrand(purchase, id),
            );
      batch.set(
        _pantry.doc(id),
        {
          if (item != null)
            ..._details(item)
          else
            _backup: known != null
                ? _details(known)
                : withinLimits({
                    'name': line!.name,
                    'unit': line.unit,
                    'category': line.category,
                  }),
          'qty': FieldValue.increment(qty),
          if (brand != null && brand != before?.brand)
            'brand': clip(brand, 200),
          if (qty > 0) _revived: true,
        },
        SetOptions(merge: true),
      );
      ops++;
      if (entry != null) {
        batch.set(
          _movements.doc(purchaseMovementId(purchase.id, id)),
          _movement(id, item?.name ?? known?.name ?? line!.name, entry.qty,
              purchaseMovementType(entry.qty), purchase.at),
        );
        ops++;
      }
    }
    if (ops > maxBatchOps) {
      throw const AppFailure(
        'Compra grande demais para salvar de uma vez (máximo de 249 produtos '
        'diferentes). Divida em duas compras.',
      );
    }

    final inBatch = listItemIds.take(maxBatchOps - ops).toList();
    for (final id in inBatch) {
      // Merge: also works when the other phone removed the item meanwhile.
      batch.set(_list.doc(id), _closing(purchase.id), SetOptions(merge: true));
    }

    try {
      await batch.commit();
    } on FirebaseException catch (e) {
      // Purchases can be created but never changed, so repeating one makes the
      // server refuse the whole batch: nothing was duplicated.
      if (e.code == 'permission-denied') {
        if (await _exists(purchaseDoc, Source.server)) {
          if (await _exists(
              _purchases.doc(voidIdOf(purchase.id)), Source.server)) {
            throw const AppFailure(
              'Essa compra tinha sido anulada no outro celular. Para guardar '
              'de novo, salve mais uma vez.',
            );
          }
          return;
        }
        if (replacedDoc != null &&
            await _exists(replacedDoc, Source.server)) {
          throw alreadyReplacedFailure();
        }
        for (final id in inBatch) {
          final item = await _get(_list.doc(id), Source.server);
          if (item?.data()?[_closedBy] != null) throw _alreadyClosedFailure();
        }
      }
      rethrow;
    }
    // Only for huge lists, and only once the purchase itself is safe.
    _sendInChunks(listItemIds.skip(inBatch.length).toList(),
        (b, id) => b.set(
            _list.doc(id), _closing(purchase.id), SetOptions(merge: true)));
  }

  _Json _purchaseData(Purchase purchase) => {
        ...withinLimits(purchase.toMap()),
        'byUid': _user.uid,
        'items': [for (final i in purchase.items) withinLimits(i.toMap())],
      };
}
