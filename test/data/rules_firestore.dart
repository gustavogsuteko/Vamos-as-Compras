import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

/// The fake has no security rules and applies batches piece by piece. This one
/// refuses a whole batch, at once, when it repeats something firestore.rules
/// only accepts once: creating a purchase, movement or replacement mark, or
/// closing a list item. The rules themselves are tested in tools/rules-test.
class RulesFirestore extends FakeFirebaseFirestore {
  static const _createOnly = {'purchases', 'movements', 'replaced'};

  /// Operations of each accepted batch.
  final batches = <int>[];
  FirebaseException? refuseWith;
  final _taken = <String>{};
  Future<void> _applying = Future.value();

  @override
  WriteBatch batch() => _RulesBatch(this, super.batch());

  void _accept(Map<String, bool> writes) {
    if (refuseWith case final error?) throw error;
    final once = [
      for (final MapEntry(key: path, value: closes) in writes.entries)
        if (closes || _createOnly.contains(path.split('/').reversed.elementAt(1)))
          path,
    ];
    if (once.any(_taken.contains)) {
      throw FirebaseException(
          plugin: 'cloud_firestore', code: 'permission-denied');
    }
    _taken.addAll(once);
  }
}

class _RulesBatch implements WriteBatch {
  _RulesBatch(this._db, this._real);
  final RulesFirestore _db;
  final WriteBatch _real;
  final _sets = <String, bool>{};
  int _ops = 0;

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    _ops++;
    _sets[document.path] = data is Map && data['closedBy'] != null;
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
    try {
      _db._accept(_sets);
    } catch (_) {
      // The server only answers after what it accepted first is in place.
      await _db._applying;
      rethrow;
    }
    _db.batches.add(_ops);
    await (_db._applying = _real.commit());
  }
}
