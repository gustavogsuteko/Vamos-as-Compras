import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/models.dart';
import '../../core/repositories.dart';
import 'firebase_failures.dart';

/// No I, L, O, 0 or 1: easy to dictate and to type.
const inviteAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const inviteLength = 8;
const inviteValidity = Duration(hours: 48);

String generateInviteCode() {
  final random = Random.secure();
  return String.fromCharCodes([
    for (var i = 0; i < inviteLength; i++)
      inviteAlphabet.codeUnitAt(random.nextInt(inviteAlphabet.length)),
  ]);
}

class FirebaseSessionRepository implements SessionRepository {
  FirebaseSessionRepository({
    required this._auth,
    required this._db,
    this.profileTimeout = const Duration(seconds: 10),
    this._now = DateTime.now,
  });

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;
  final DateTime Function() _now;

  /// How long to wait for a profile that is not on this device yet.
  final Duration profileTimeout;

  @override
  bool get isLocalOnly => false;

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      _db.collection('users').doc(uid);

  static String _authName(User user) {
    final name = user.displayName?.trim() ?? '';
    return name.isNotEmpty ? name : (user.email ?? '').split('@').first;
  }

  @override
  Stream<AppUser?> watchUser() => Stream.multi((out) {
        StreamSubscription<Object?>? profile;
        Timer? waiting;

        void stopProfile() {
          waiting?.cancel();
          profile?.cancel();
          profile = null;
        }

        final session = _auth.authStateChanges().listen((user) {
          stopProfile();
          if (user == null) {
            out.add(null);
            return;
          }
          // "Not in the cache" is not "has no house": saying so would send the
          // user to the create-house screen. Wait for the server instead.
          waiting = Timer(
            profileTimeout,
            () => out.addError(const AppFailure(
              'Não foi possível carregar sua conta. Verifique a internet.',
            )),
          );
          profile = _userDoc(user.uid)
              .snapshots(includeMetadataChanges: true)
              .where((doc) => doc.exists || !doc.metadata.isFromCache)
              .map((doc) {
            final data = doc.data();
            final name = data?['name'] as String? ?? '';
            return (
              name.isEmpty ? _authName(user) : name,
              data?['houseId'] as String?,
            );
          })
              // Metadata-only events repeat the same values.
              .distinct()
              .listen((v) {
            waiting?.cancel();
            out.add(AppUser(uid: user.uid, name: v.$1, houseId: v.$2));
          }, onError: (Object e) {
            waiting?.cancel();
            // Signing out closes the listener with a permission error.
            if (_auth.currentUser?.uid != user.uid) return;
            out.addError(onlineFailure(
              e,
              denied: 'Sem permissão para carregar sua conta. Entre de novo.',
            ));
          });
        }, onError: (Object e) => out.addError(authFailure(e)));

        out.onCancel = () {
          stopProfile();
          return session.cancel();
        };
      });

  @override
  Future<void> signIn(String email, String password) async {
    try {
      await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } catch (e) {
      throw authFailure(e);
    }
  }

  @override
  Future<void> signUp(String name, String email, String password) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw const AppFailure('Informe seu nome.');
    if (cleanName.length > 80) {
      throw const AppFailure('Use um nome mais curto (até 80 letras).');
    }
    final User user;
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      user = credential.user!;
    } catch (e) {
      throw authFailure(e);
    }
    // The account exists from here on, so a hiccup must not look like a failed
    // sign-up. Creating or joining a house writes the profile again.
    try {
      await Future.wait([
        user.updateDisplayName(cleanName),
        _userDoc(user.uid).set({'name': cleanName}, SetOptions(merge: true)),
      ]).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  @override
  Future<void> resetPassword(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      // Do not reveal whether an e-mail has an account.
      if (e.code == 'user-not-found') return;
      throw authFailure(e);
    } catch (e) {
      throw authFailure(e);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } catch (e) {
      throw authFailure(e);
    }
  }

  User get _user =>
      _auth.currentUser ?? (throw const AppFailure('Entre na sua conta.'));

  /// Transactions go straight to the server and fail offline, leaving nothing
  /// queued. That is wanted here: opening a house whose creation the server has
  /// not seen yet would make every listener fail with "permission denied".
  Future<T> _online<T>(
    Future<T> Function(Transaction tx) body, {
    required String denied,
  }) async {
    try {
      return await _db
          .runTransaction(body, timeout: const Duration(seconds: 15))
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const AppFailure(
        'A internet está lenta demais. Verifique a conexão e tente de novo.',
      );
    } catch (e) {
      throw onlineFailure(e, denied: denied);
    }
  }

  @override
  Future<void> createHouse(String name, {String city = 'Curitiba'}) async {
    final user = _user;
    final houseName = name.trim().isEmpty ? 'Nossa casa' : name.trim();
    final house = _db.collection('houses').doc();
    await _online((tx) async {
      final profile = (await tx.get(_userDoc(user.uid))).data();
      if (profile?['houseId'] != null) {
        throw const AppFailure('Você já faz parte de uma casa.');
      }
      final myName = profile?['name'] as String? ?? _authName(user);
      tx.set(house, {
        'name': houseName,
        'city': city,
        'memberIds': [user.uid],
        'members': {user.uid: myName},
      });
      tx.set(_userDoc(user.uid), {'name': myName, 'houseId': house.id});
    }, denied: 'O Firebase recusou a criação da casa. As regras foram publicadas?');
  }

  @override
  Future<String> createInvite() async {
    final user = _user;
    return _online((tx) async {
      final profile = (await tx.get(_userDoc(user.uid))).data();
      final houseId = profile?['houseId'] as String?;
      if (houseId == null) {
        throw const AppFailure('Crie uma casa antes de convidar alguém.');
      }
      var code = generateInviteCode();
      while ((await tx.get(_db.collection('invites').doc(code))).exists) {
        code = generateInviteCode();
      }
      tx.set(_db.collection('invites').doc(code), {
        'houseId': houseId,
        'createdBy': user.uid,
        'expiresAt': Timestamp.fromDate(_now().add(inviteValidity)),
      });
      return code;
    },
        denied: 'O convite foi recusado. Confira se a data e a hora do celular '
            'estão no automático.');
  }

  @override
  Future<void> joinHouse(String code) async {
    final user = _user;
    final clean = code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    if (clean.length != inviteLength) {
      throw const AppFailure('O código do convite tem 8 letras e números.');
    }
    const invalid = AppFailure(
      'Convite inválido ou vencido. Peça um código novo.',
    );
    final invite = _db.collection('invites').doc(clean);

    // Someone coming back to a house they never left only needs the profile
    // changed. Outsiders are not allowed to read the house at all.
    var alreadyMember = false;
    try {
      final houseId = (await invite
              .get(const GetOptions(source: Source.server))
              .timeout(const Duration(seconds: 15)))
          .data()?['houseId'] as String?;
      if (houseId == null) throw invalid;
      try {
        final house = await _db
            .collection('houses')
            .doc(houseId)
            .get(const GetOptions(source: Source.server))
            .timeout(const Duration(seconds: 15));
        alreadyMember =
            (house.data()?['memberIds'] as List? ?? const []).contains(user.uid);
      } on FirebaseException catch (e) {
        if (e.code != 'permission-denied') rethrow;
      }
    } on TimeoutException {
      throw const AppFailure(
        'A internet está lenta demais. Verifique a conexão e tente de novo.',
      );
    } catch (e) {
      throw onlineFailure(e, denied: invalid.message);
    }

    await _online((tx) async {
      final data = (await tx.get(invite)).data();
      final profile = (await tx.get(_userDoc(user.uid))).data();
      final expires = data?['expiresAt'];
      if (data == null ||
          expires is! Timestamp ||
          !expires.toDate().isAfter(_now())) {
        throw invalid;
      }
      final houseId = data['houseId'] as String;
      if (profile?['houseId'] == houseId) {
        throw const AppFailure('Você já faz parte desta casa.');
      }
      final myName = profile?['name'] as String? ?? _authName(user);
      if (!alreadyMember) {
        tx.update(_db.collection('houses').doc(houseId), {
          'memberIds': FieldValue.arrayUnion([user.uid]),
          'members.${user.uid}': myName,
          'joinCode': clean,
        });
      }
      tx.set(_userDoc(user.uid), {'name': myName, 'houseId': houseId});
    }, denied: invalid.message);
  }
}
