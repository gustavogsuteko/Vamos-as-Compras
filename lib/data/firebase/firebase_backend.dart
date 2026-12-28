import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/models.dart';
import '../../core/repositories.dart';
import '../backend.dart';
import 'firebase_house_repository.dart';
import 'firebase_session_repository.dart';

class FirebaseBackend implements Backend {
  FirebaseBackend({required FirebaseAuth auth, required this.db})
      : session = FirebaseSessionRepository(auth: auth, db: db);

  final FirebaseFirestore db;

  @override
  final SessionRepository session;

  @override
  OpenedHouse openHouse(AppUser user) {
    final repository = FirebaseHouseRepository(db: db, user: user);
    return (repository: repository, close: repository.dispose);
  }
}
