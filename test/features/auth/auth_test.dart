import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vamos_as_compras/app.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/backend.dart';
import 'package:vamos_as_compras/data/local/local_repositories.dart';
import 'package:vamos_as_compras/data/local/local_store.dart';
import 'package:vamos_as_compras/data/providers.dart';

/// Session with accounts; house data comes from the local store.
class FakeSession implements SessionRepository, Backend {
  FakeSession(this.store);
  final LocalStore store;
  final users = StreamController<AppUser?>();
  final calls = <String>[];
  AppFailure? fail;

  void _call(String c) {
    calls.add(c);
    if (fail != null) throw fail!;
  }

  @override
  SessionRepository get session => this;
  @override
  OpenedHouse openHouse(AppUser user) =>
      (repository: LocalHouseRepository(store, user), close: () {});
  @override
  bool get isLocalOnly => false;
  @override
  Stream<AppUser?> watchUser() => users.stream;
  @override
  Future<void> signIn(String email, String password) async {
    _call('signIn $email');
    users.add(const AppUser(uid: 'u', name: 'Ana'));
  }

  @override
  Future<void> signUp(String name, String email, String password) async =>
      _call('signUp $name $email');
  @override
  Future<void> resetPassword(String email) async => _call('reset $email');
  @override
  Future<void> signOut() async {
    _call('signOut');
    users.add(null);
  }

  @override
  Future<void> createHouse(String name, {String city = 'Curitiba'}) async =>
      _call('create $name $city');
  @override
  Future<String> createInvite() async {
    _call('invite');
    return 'ABCD2345';
  }

  @override
  Future<void> cancelInvite() async => _call('cancelInvite');
  @override
  Future<void> removeMember(String uid) async => _call('remove $uid');
  @override
  Future<void> leaveHouse() async {
    _call('leave');
    users.add(const AppUser(uid: 'u', name: 'Ana'));
  }

  @override
  Future<void> joinHouse(String code) async {
    _call('join $code');
    users.add(const AppUser(uid: 'u', name: 'Ana', houseId: 'h'));
  }
}

void main() {
  Future<FakeSession> start(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final session = FakeSession((await t.runAsync(LocalStore.open))!);
    session.users.add(null);
    await t.pumpWidget(
      ProviderScope(
        overrides: [backendProvider.overrideWithValue(session)],
        child: const App(),
      ),
    );
    await t.pumpAndSettle();
    return session;
  }

  testWidgets('sign in, join with code, invite and sign out', (t) async {
    final s = await start(t);
    await t.tap(find.byKey(const Key('auth-submit')));
    await t.pump();
    expect(find.text('Confira o e-mail'), findsOneWidget);
    expect(s.calls, isEmpty);

    await t.enterText(find.byKey(const Key('auth-email')), 'ana@exemplo.com');
    await t.enterText(find.byKey(const Key('auth-password')), 'segredo');
    s.fail = const AppFailure('E-mail ou senha não conferem.');
    await t.tap(find.byKey(const Key('auth-submit')));
    await t.pumpAndSettle();
    expect(find.text('E-mail ou senha não conferem.'), findsOneWidget);

    s.fail = null;
    await t.tap(find.byKey(const Key('auth-submit')));
    await t.pumpAndSettle();
    expect(find.text('Como quer começar?'), findsOneWidget);

    await t.tap(find.text('Tenho um código'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('invite-code')), 'abcd 2345');
    await t.tap(find.byKey(const Key('house-submit')));
    await t.pumpAndSettle();
    expect(find.text('Lista de compras'), findsOneWidget);

    await t.tap(find.text('Casa'));
    await t.pumpAndSettle();
    await t.tap(find.text('Convidar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Gerar código'));
    await t.pumpAndSettle();
    expect(find.text('ABCD2345'), findsOneWidget);
    await t.tap(find.byTooltip('Fechar'));
    await t.pumpAndSettle();

    await t.scrollUntilVisible(find.text('Sair da conta'), 200);
    await t.tap(find.text('Sair da conta'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(TextButton, 'Sair da conta'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('auth-email')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('create account, recover password and create house', (t) async {
    final s = await start(t);
    await t.tap(find.text('Esqueci a senha'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('auth-email')), 'ana@exemplo.com');
    await t.tap(find.byKey(const Key('auth-submit')));
    await t.pumpAndSettle();
    expect(find.textContaining('Se houver uma conta'), findsOneWidget);

    await t.tap(find.text('Já tenho conta'));
    await t.pumpAndSettle();
    await t.tap(find.text('Criar conta'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('auth-name')), 'Ana');
    await t.enterText(find.byKey(const Key('auth-password')), 'segredo');
    await t.ensureVisible(find.byKey(const Key('auth-submit')));
    await t.tap(find.byKey(const Key('auth-submit')));
    await t.pumpAndSettle();
    s.users.add(const AppUser(uid: 'u', name: 'Ana'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('house-submit')));
    await t.pumpAndSettle();
    expect(s.calls, [
      'reset ana@exemplo.com',
      'signUp Ana ana@exemplo.com',
      'create Nossa casa Curitiba',
    ]);
  });
}
