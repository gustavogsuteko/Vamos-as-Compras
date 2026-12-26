import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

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

/// Null for the leftover of a withdrawal from an already deleted item.
PantryItem? pantryItemFromDoc(String id, Map<String, dynamic> data) {
  final deleted = data['name'] == null;
  final item = PantryItem.fromMap(id, {
    if (deleted) ..._Json.from(data[_backup] as Map? ?? const {}),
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
        return House(
          id: doc.id,
          name: data['name'] as String? ?? '',
          city: data['city'] as String? ?? 'Curitiba',
          members: Map<String, String>.from(data['members'] as Map? ?? {}),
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
  Stream<List<ListItem>> watchList() => _list.snapshots().map((snap) =>
      sortedList(snap.docs.map((d) => ListItem.fromMap(d.id, d.data()))));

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
      if (e.code == 'permission-denied' &&
          await _exists(doc, Source.server) == false) {
        throw FirebaseException(plugin: e.plugin, code: 'not-found');
      }
      rethrow;
    }
  }

  void _sendInChunks<T>(List<T> items, void Function(WriteBatch, T) add) {
    for (var start = 0; start < items.length; start += maxBatchOps) {
      final batch = _db.batch();
      items.skip(start).take(maxBatchOps).forEach((i) => add(batch, i));
      _send(batch.commit);
    }
  }

  static _Json _details(PantryItem item) => item.toMap()..remove('qty');

  _Json _movement(String itemId, String name, double delta, MovementType type,
          DateTime at) =>
      Movement(
        id: '',
        pantryItemId: itemId,
        itemName: name,
        delta: delta,
        type: type,
        byUid: _user.uid,
        byName: _user.name,
        at: at,
      ).toMap();

  @override
  void savePantryItem(PantryItem item, {required bool isNew}) {
    final doc = _pantry.doc(item.id);
    _send(() =>
        isNew ? doc.set(item.toMap()) : _update(doc, _details(item)));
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
  void addListItems(List<ListItem> items) => _sendInChunks(
      items, (batch, i) => batch.set(_list.doc(i.id), i.toMap()));

  @override
  void updateListItem(ListItem before, ListItem after) {
    final old = before.toMap();
    final changed = after.toMap()..removeWhere((k, v) => old[k] == v);
    if (changed.isEmpty) return;
    _send(() => _update(_list.doc(after.id), changed));
  }

  @override
  void removeListItems(List<String> ids) =>
      _sendInChunks(ids, (batch, id) => batch.delete(_list.doc(id)));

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

  /// Null when it could not be determined (cache miss, offline, no access).
  Future<bool?> _exists(DocumentReference<_Json> doc, Source source) async {
    try {
      return (await doc
              .get(GetOptions(source: source))
              .timeout(const Duration(seconds: 10)))
          .exists;
    } catch (_) {
      return null;
    }
  }

  Future<void> _commitPurchase(
    Purchase purchase,
    Map<String, StockChange> changes,
    List<String> listItemIds,
    List<PantryItem> newPantryItems,
  ) async {
    final purchaseDoc = _purchases.doc(purchase.id);
    // Repeated after the app was reopened, possibly offline.
    if (await _exists(purchaseDoc, Source.cache) == true) return;

    final replacesId = purchase.replacesId;
    final replacedDoc = replacesId == null ? null : _replaced.doc(replacesId);
    if (replacedDoc != null &&
        await _exists(replacedDoc, Source.cache) == true) {
      throw alreadyReplacedFailure();
    }

    final created = {for (final i in newPantryItems) i.id: i};
    final batch = _db.batch()..set(purchaseDoc, purchase.toMap());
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
      batch.set(
        _pantry.doc(id),
        {
          if (item != null)
            ..._details(item)
          else
            _backup: known != null
                ? _details(known)
                : {
                    'name': line!.name,
                    'unit': line.unit,
                    'category': line.category,
                  },
          'qty': FieldValue.increment(qty),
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
      batch.delete(_list.doc(id));
    }

    try {
      await batch.commit();
    } on FirebaseException catch (e) {
      // Purchases can be created but never changed, so repeating one makes the
      // server refuse the whole batch: nothing was duplicated.
      if (e.code == 'permission-denied') {
        if (await _exists(purchaseDoc, Source.server) == true) return;
        if (replacedDoc != null &&
            await _exists(replacedDoc, Source.server) == true) {
          throw alreadyReplacedFailure();
        }
      }
      rethrow;
    }
    // Only for huge lists, and only once the purchase itself is safe.
    _sendInChunks(listItemIds.skip(inBatch.length).toList(),
        (b, id) => b.delete(_list.doc(id)));
  }
}
