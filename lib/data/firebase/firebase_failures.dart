import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../core/repositories.dart';

const _offline = 'Sem conexão com a internet. Conecte-se e tente de novo.';

AppFailure authFailure(Object error) {
  if (error is AppFailure) return error;
  debugPrint('Auth: $error');
  final code = error is FirebaseException ? error.code : '';
  return AppFailure(switch (code) {
    'invalid-credential' ||
    'wrong-password' ||
    'user-not-found' =>
      'E-mail ou senha incorretos.',
    'invalid-email' => 'Esse e-mail não parece válido.',
    'email-already-in-use' => 'Não foi possível criar a conta com esse e-mail. Se você já tem uma, '
          'entre ou use "Esqueci a senha".',
    'weak-password' => 'Escolha uma senha com pelo menos 6 caracteres.',
    'user-disabled' => 'Essa conta foi desativada.',
    'too-many-requests' =>
      'Muitas tentativas seguidas. Espere alguns minutos e tente de novo.',
    'network-request-failed' => _offline,
    'admin-restricted-operation' =>
      'O cadastro de contas novas está desligado. Peça a quem cuida do app '
          'para ligar no Firebase.',
    'operation-not-allowed' =>
      'O login por e-mail e senha não está ativado no Firebase.',
    _ => 'Não foi possível concluir. Tente de novo em instantes.',
  });
}

/// For operations that only make sense online (create/join house, invites).
AppFailure onlineFailure(Object error, {required String denied}) {
  if (error is AppFailure) return error;
  debugPrint('Firestore: $error');
  final code = error is FirebaseException ? error.code : '';
  return AppFailure(switch (code) {
    'permission-denied' => denied,
    'unavailable' || 'deadline-exceeded' => _offline,
    _ => 'Não foi possível concluir. Tente de novo em instantes.',
  });
}

/// For writes sent in the background and refused by the server.
AppFailure writeFailure(Object error) {
  if (error is AppFailure) return error;
  debugPrint('Firestore: $error');
  final code = error is FirebaseException ? error.code : '';
  return AppFailure(switch (code) {
    'not-found' =>
      'Esse item foi apagado em outro celular, então a alteração não valeu.',
    'permission-denied' =>
      'A nuvem recusou a última alteração e ela foi desfeita. Confira se você '
          'ainda faz parte desta casa.',
    'resource-exhausted' =>
      'O limite gratuito do Firebase de hoje acabou. As alterações podem '
          'demorar para sincronizar.',
    _ => 'A última alteração não foi salva na nuvem. Tente de novo.',
  });
}
