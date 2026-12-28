import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vamos_as_compras/account_scope.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/backend.dart';
import 'package:vamos_as_compras/data/firebase/firebase_house_repository.dart';

class _Cloud implements Backend, SessionRepository {
  final db = FakeFirebaseFirestore();
  final users = StreamController<AppUser?>.broadcast();
  final calls = <String>[];
  AppFailure? fail;
  AppUser? now;

  void become(AppUser? user) => users.add(now = user);
  Future<void> _call(String c) async {
    calls.add(c);
    if (fail case final f?) throw f;
  }

  @override
  SessionRepository get session => this;
  @override
  bool get isLocalOnly => false;
  @override
  Stream<AppUser?> watchUser() async* {
    yield now;
    yield* users.stream;
  }

  @override
  OpenedHouse openHouse(AppUser user) {
    final repo = FirebaseHouseRepository(db: db, user: user);
    return (repository: repo, close: repo.dispose);
  }

  @override
  Future<void> removeMember(String uid) => _call('remove $uid');
  @override
  Future<void> leaveHouse() => _call('leave');
  @override
  Future<void> cancelInvite() => _call('cancel');
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

void main() {
  Future<_Cloud> open(WidgetTester t, String uid) async {
    SharedPreferences.setMockInitialValues({});
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 1200);
    addTearDown(t.view.reset);
    final cloud = _Cloud();
    await cloud.db.collection('houses').doc('h').set({
      'name': 'Lar',
      'city': 'Curitiba',
      'memberIds': ['a', 'b'],
      'members': {'a': 'Ana', 'b': 'Bia'},
      'inviteCode': 'ABCD2345',
      'inviteUntil': DateTime.now().add(const Duration(hours: 5)),
    });
    await cloud.db.doc('houses/h/list/x').set({'name': 'Leite', 'qty': 1});
    cloud.now = AppUser(uid: uid, name: uid, houseId: 'h');
    await t.pumpWidget(AccountScope(backend: cloud));
    await t.pumpAndSettle();
    return cloud;
  }

  testWidgets('quem criou a casa remove, vê a recusa e cancela convite', (
    t,
  ) async {
    final cloud = await open(t, 'a');
    await t.tap(find.text('Casa'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Remover Ana'), findsNothing);
    cloud.fail = const AppFailure('Sem conexão.');
    await t.tap(find.byTooltip('Remover Bia'));
    await t.pumpAndSettle();
    await t.tap(find.text('Remover'));
    await t.pumpAndSettle();
    expect(find.text('Sem conexão.'), findsOneWidget);
    cloud.fail = null;
    await t.tap(find.text('Remover'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancelar convite'));
    await t.pumpAndSettle();
    expect(cloud.calls, ['remove b', 'remove b', 'cancel']);
  });

  testWidgets('os outros moradores só podem sair', (t) async {
    final cloud = await open(t, 'b');
    await t.tap(find.text('Casa'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Remover Ana'), findsNothing);
    await t.tap(find.text('Sair desta casa'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sair da casa'));
    await t.pumpAndSettle();
    expect(cloud.calls, ['leave']);
  });

  testWidgets('outra conta no mesmo aparelho não vê a casa anterior', (t) async {
    final cloud = await open(t, 'a');
    expect(find.text('Leite'), findsOneWidget);
    cloud.become(null);
    await t.pumpAndSettle();
    expect(find.text('Leite'), findsNothing);
    cloud.become(const AppUser(uid: 'z', name: 'Zoe', houseId: 'outra'));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 16));
      expect(find.text('Leite'), findsNothing);
    }
  });

  testWidgets('no computador as abas ficam à esquerda e nada se perde', (
    t,
  ) async {
    await open(t, 'a');
    await t.enterText(find.byKey(const Key('quick-add-field')), 'meia palavra');
    t.view.physicalSize = const Size(1366, 768);
    await t.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('meia palavra'), findsOneWidget);
    await t.tap(find.text('Despensa'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
