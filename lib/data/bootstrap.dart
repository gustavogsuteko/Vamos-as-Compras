import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/repositories.dart';
import 'backend.dart';
import 'firebase/firebase_backend.dart';
import 'local/local_repositories.dart';

/// Values given with --dart-define. They identify the project and are not
/// secrets: access is protected by login and by firestore.rules.
class FirebaseConfig {
  const FirebaseConfig({
    this.apiKey = '',
    this.projectId = '',
    this.messagingSenderId = '',
    this.appId = '',
    this.emulatorHost = '',
  });

  factory FirebaseConfig.fromEnvironment() => FirebaseConfig(
        apiKey: const String.fromEnvironment('FIREBASE_API_KEY'),
        projectId: const String.fromEnvironment('FIREBASE_PROJECT_ID'),
        messagingSenderId:
            const String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID'),
        appId: kIsWeb
            ? const String.fromEnvironment('FIREBASE_APP_ID_WEB')
            : defaultTargetPlatform == TargetPlatform.iOS
                ? const String.fromEnvironment('FIREBASE_APP_ID_IOS')
                : const String.fromEnvironment('FIREBASE_APP_ID_ANDROID'),
        emulatorHost: const String.fromEnvironment('FIREBASE_EMULATOR_HOST'),
      );

  final String apiKey, projectId, messagingSenderId, appId, emulatorHost;

  List<String> get missing => [
        if (apiKey.isEmpty) 'FIREBASE_API_KEY',
        if (projectId.isEmpty) 'FIREBASE_PROJECT_ID',
        if (messagingSenderId.isEmpty) 'FIREBASE_MESSAGING_SENDER_ID',
        if (appId.isEmpty) 'FIREBASE_APP_ID_(ANDROID, IOS ou WEB)',
      ];

  bool get isEmpty => missing.length == 4;
}

/// Prepares the data layer. Without any Firebase value the app runs in local
/// mode. A partial or failing configuration throws [AppFailure] instead of
/// quietly storing the family's data on a single phone.
Future<Backend> bootstrap({FirebaseConfig? config}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final c = config ?? FirebaseConfig.fromEnvironment();
  if (c.isEmpty) return LocalBackend.open();
  if (c.missing.isNotEmpty) {
    throw AppFailure(
      'Configuração do Firebase incompleta. Falta: ${c.missing.join(', ')}.',
    );
  }

  try {
    if (c.emulatorHost.isNotEmpty) {
      // Without this, a reloaded web release build restores the session against
      // the production login before the emulator is configured.
      FirebaseAuth.persistWebEmulatorOrigin = true;
    }
    await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: c.apiKey,
        appId: c.appId,
        messagingSenderId: c.messagingSenderId,
        projectId: c.projectId,
        authDomain: '${c.projectId}.firebaseapp.com',
      ),
    );
    final auth = FirebaseAuth.instance;
    final db = FirebaseFirestore.instance;
    db.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      webPersistentTabManager: WebPersistentMultipleTabManager(),
    );
    if (c.emulatorHost.isNotEmpty) {
      db.useFirestoreEmulator(c.emulatorHost, 8080);
      await auth.useAuthEmulator(c.emulatorHost, 9099);
    }
    // Language of the password reset e-mail.
    await auth.setLanguageCode('pt-BR');
    return FirebaseBackend(auth: auth, db: db);
  } catch (e) {
    debugPrint('Firebase: $e');
    throw const AppFailure(
      'Não foi possível iniciar o Firebase. Confira a configuração do app.',
    );
  }
}
