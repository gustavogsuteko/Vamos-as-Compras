import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vamos_as_compras/app.dart';
import 'package:vamos_as_compras/data/firebase/firebase_backend.dart';
import 'package:vamos_as_compras/data/providers.dart';

import '../list/app_harness.dart';

/// Airplane mode: the cache answers, the server never does.
class _OfflineFirestore extends FakeFirebaseFirestore {
  @override
  WriteBatch batch() => _OfflineBatch(super.batch());

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> handler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) => throw StateError('Opening the app used a transaction');
}

class _OfflineBatch implements WriteBatch {
  _OfflineBatch(this._real);
  final WriteBatch _real;

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) =>
      _real.set(document, data, options);
  @override
  void update<T>(DocumentReference<T> document, T data) =>
      _real.update(document, data);
  @override
  void delete(DocumentReference document) => _real.delete(document);

  /// Applied to the cache, never confirmed.
  @override
  Future<void> commit() {
    unawaited(_real.commit());
    return Completer<void>().future;
  }
}

class _User implements User {
  @override
  String get uid => 'ana';
  @override
  String get email => 'ana@exemplo.com';
  @override
  String? get displayName => 'Ana';
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Opening the app called User.${i.memberName}');
}

/// Only the session kept on the phone. Anything else would need the network.
class _OfflineAuth implements FirebaseAuth {
  @override
  User? get currentUser => _User();
  @override
  Stream<User?> authStateChanges() => Stream.value(_User());
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Opening the app called Auth.${i.memberName}');
}

void main() {
  testWidgets('signed-in user opens the list and adds items with no network', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    final db = _OfflineFirestore();
    await db.doc('users/ana').set({'name': 'Ana', 'houseId': 'casa'});
    await db.doc('houses/casa').set({
      'name': 'Nossa casa',
      'memberIds': ['ana'],
      'members': {'ana': 'Ana'},
    });
    await db.doc('houses/casa/list/v').set(item('v', 'Vela').toMap());

    await t.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(
            FirebaseBackend(auth: _OfflineAuth(), db: db),
          ),
        ],
        child: const App(),
      ),
    );
    // Only frames: no time passes, so nothing can be waiting for a timeout.
    for (var i = 0; i < 10; i++) {
      await t.pump();
    }
    expect(find.text('Vela'), findsOneWidget);

    await t.enterText(find.byKey(const Key('quick-add-field')), 'prego');
    await t.testTextInput.receiveAction(TextInputAction.done);
    for (var i = 0; i < 10; i++) {
      await t.pump();
    }
    expect(find.text('2 itens para comprar'), findsOneWidget);

    await t.pumpAndSettle(const Duration(seconds: 12));
    expect(find.text('Lista de compras'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
