import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/firebase/firebase_house_repository.dart';
import 'package:vamos_as_compras/data/firebase/firebase_session_repository.dart';

class _User implements User {
  _User(this.uid, this.email);
  @override
  final String uid;
  @override
  final String email;
  @override
  String? displayName;
  @override
  Future<void> updateDisplayName(String? name) async => displayName = name;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Credential implements UserCredential {
  _Credential(this.user);
  @override
  final User user;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Auth implements FirebaseAuth {
  final _changes = StreamController<User?>.broadcast();
  @override
  User? currentUser;
  String? failWith;

  void _check() {
    if (failWith case final code?) throw FirebaseAuthException(code: code);
  }

  void _set(User? user) => _changes.add(currentUser = user);

  @override
  Stream<User?> authStateChanges() async* {
    yield currentUser;
    yield* _changes.stream;
  }

  @override
  Future<UserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    _check();
    final user = _User(email.split('@').first, email);
    _set(user);
    return _Credential(user);
  }

  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) =>
      createUserWithEmailAndPassword(email: email, password: password);

  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    ActionCodeSettings? actionCodeSettings,
  }) async =>
      _check();

  @override
  Future<void> signOut() async => _set(null);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Matcher failsWith(String text) => throwsA(isA<AppFailure>()
    .having((f) => f.message, 'message', contains(text)));

void main() {
  late FakeFirebaseFirestore db;
  var now = day0;

  ({_Auth auth, FirebaseSessionRepository repo}) phone() {
    final auth = _Auth();
    return (
      auth: auth,
      repo: FirebaseSessionRepository(auth: auth, db: db, now: () => now),
    );
  }

  setUp(() {
    db = FakeFirebaseFirestore();
    now = day0;
  });

  test('cadastro, casa, convite e entrada da segunda pessoa', () async {
    final ana = phone(), bia = phone();
    final seen = <AppUser?>[];
    final sub = ana.repo.watchUser().listen(seen.add);
    await pumpEventQueue();
    expect(seen.single, isNull);

    await ana.repo.signUp(' Ana ', 'ana@exemplo.com', 'segredo');
    await pumpEventQueue();
    expect((seen.last?.name, seen.last?.houseId), ('Ana', null));

    await ana.repo.createHouse('Lar');
    await pumpEventQueue();
    final houseId = seen.last!.houseId!;
    final code = await ana.repo.createInvite();
    expect(code, matches(RegExp(r'^[A-HJKMNP-Z2-9]{8}$')));

    await bia.repo.signUp('Bia', 'bia@exemplo.com', 'segredo');
    // Typed the way people type codes.
    await bia.repo.joinHouse(
        ' ${code.substring(0, 4).toLowerCase()}-${code.substring(4)} ');
    expect((await bia.repo.watchUser().first)?.houseId, houseId);
    final house =
        await FirebaseHouseRepository(db: db, user: seen.last!).watchHouse().first;
    expect(house.name, 'Lar');
    expect(house.members, {'ana': 'Ana', 'bia': 'Bia'});
    await expectLater(bia.repo.joinHouse(code), failsWith('já faz parte'));
    await expectLater(ana.repo.createHouse('Outra'), failsWith('já faz parte'));

    await ana.repo.signOut();
    await pumpEventQueue();
    expect(seen.last, isNull);
    await sub.cancel();
  });

  test('convite vence em 48 horas; código errado é recusado', () async {
    final ana = phone(), bia = phone();
    await ana.repo.signUp('Ana', 'ana@exemplo.com', 'segredo');
    await expectLater(ana.repo.createInvite(), failsWith('Crie uma casa'));
    await ana.repo.createHouse('');
    final code = await ana.repo.createInvite();
    await bia.repo.signUp('Bia', 'bia@exemplo.com', 'segredo');
    await expectLater(bia.repo.joinHouse('ABC'), failsWith('8 letras'));
    await expectLater(bia.repo.joinHouse('ZZZZZZZZ'), failsWith('inválido'));
    now = day0.add(const Duration(hours: 48, minutes: 1));
    await expectLater(bia.repo.joinHouse(code), failsWith('vencido'));
    now = day0.add(const Duration(hours: 47));
    await bia.repo.joinHouse(code);
  });

  test('remover, sair e cancelar convite', () async {
    final ana = phone(), bia = phone();
    await ana.repo.signUp('Ana', 'ana@exemplo.com', 'segredo');
    await ana.repo.createHouse('Lar');
    await expectLater(ana.repo.leaveHouse(), failsWith('Só você'));
    final user = (await ana.repo.watchUser().first)!;
    Future<House> house() async {
      await pumpEventQueue(); // The fake's transactions do not wait.
      return FirebaseHouseRepository(db: db, user: user).watchHouse().first;
    }

    final code = await ana.repo.createInvite();
    expect((await house()).inviteCode, code);
    expect((await house()).hasOpenInvite(now), isTrue);
    expect((await house()).hasOpenInvite(now.add(inviteValidity)), isFalse);
    await ana.repo.cancelInvite();
    expect((await house()).inviteCode, isNull);

    await bia.repo.signUp('Bia', 'bia@exemplo.com', 'segredo');
    await bia.repo.joinHouse(await ana.repo.createInvite());
    expect((await house()).inviteCode, isNull, reason: 'gasto ao ser usado');
    expect((await house()).ownerId, 'ana');
    await ana.repo.createInvite();
    await ana.repo.removeMember('bia');
    expect((await house()).members, {'ana': 'Ana'});
    expect((await house()).inviteCode, isNull);

    // The removed phone still has the old house in its profile.
    await bia.repo.joinHouse(await ana.repo.createInvite());
    expect((await house()).members, {'ana': 'Ana', 'bia': 'Bia'});
    await ana.repo.leaveHouse();
    expect((await ana.repo.watchUser().first)?.houseId, isNull);
    expect((await house()).ownerId, 'bia');
  });

  test('erros de login em português', () async {
    final p = phone();
    for (final (code, text) in [
      ('invalid-credential', 'incorretos'),
      ('network-request-failed', 'internet'),
      ('email-already-in-use', 'Se você já tem uma'),
      ('qualquer-outro', 'Tente de novo'),
    ]) {
      p.auth.failWith = code;
      await expectLater(p.repo.signIn('a@b.c', 'x'), failsWith(text));
    }
    p.auth.failWith = 'user-not-found';
    await p.repo.resetPassword('a@b.c'); // Does not reveal who has an account.
  });

  test('códigos de convite não se repetem', () {
    expect({for (var i = 0; i < 2000; i++) generateInviteCode()}, hasLength(2000));
  });

  test('o convite guarda a validade como Timestamp', () async {
    final ana = phone();
    await ana.repo.signUp('Ana', 'ana@exemplo.com', 'segredo');
    await ana.repo.createHouse('Lar');
    final code = await ana.repo.createInvite();
    final data = (await db.collection('invites').doc(code).get()).data()!;
    expect(data['expiresAt'],
        Timestamp.fromDate(day0.add(const Duration(hours: 48))));
    expect(data.keys.toSet(), {'houseId', 'createdBy', 'expiresAt'});
  });
}

final day0 = DateTime(2026, 1, 10, 9);
