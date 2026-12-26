import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/repositories.dart';
import 'data/backend.dart';
import 'data/bootstrap.dart';
import 'data/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Intl.defaultLocale = 'pt_BR';
  // Edge to edge, as Android 15+ enforces anyway.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await _start();
}

Future<void> _start() async {
  final Backend backend;
  try {
    backend = await bootstrap();
  } catch (e) {
    debugPrint('Início: $e');
    runApp(
      StartupErrorApp(
        message: e is AppFailure
            ? e.message
            : 'Não foi possível abrir os dados do app.',
        onRetry: _start,
      ),
    );
    return;
  }
  runApp(
    ProviderScope(
      overrides: [backendProvider.overrideWithValue(backend)],
      child: const App(),
    ),
  );
}
