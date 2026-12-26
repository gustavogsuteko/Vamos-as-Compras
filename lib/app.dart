import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'features/auth/auth_gate.dart';
import 'features/home/prefs.dart';
import 'theme/app_theme.dart';
import 'widgets/widgets.dart';

const _locale = Locale('pt', 'BR');

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _app(
    themeMode: ref.watch(prefsProvider.select((p) => p.themeMode)),
    home: const AuthGate(),
  );
}

MaterialApp _app({
  required Widget home,
  ThemeMode themeMode = ThemeMode.system,
}) => MaterialApp(
  title: 'Vamos às Compras',
  debugShowCheckedModeBanner: false,
  theme: AppTheme.light(),
  darkTheme: AppTheme.dark(),
  themeMode: themeMode,
  locale: _locale,
  supportedLocales: const [_locale],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: home,
);

/// Shown when the data layer could not start (wrong Firebase configuration).
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => _app(
    home: Scaffold(
      body: SafeArea(
        child: EmptyState(
          icon: Icons.settings_suggest_rounded,
          title: 'O app não conseguiu começar',
          message: message,
          action: FilledButton(
            onPressed: onRetry,
            child: const Text('Tentar de novo'),
          ),
        ),
      ),
    ),
  );
}
