import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'features/auth/auth_gate.dart';
import 'features/home/prefs.dart';
import 'theme/app_theme.dart';
import 'widgets/widgets.dart';

const _locale = Locale('pt', 'BR');

class App extends ConsumerStatefulWidget {
  const App({super.key});

  @override
  ConsumerState<App> createState() => _AppState();
}

class _AppState extends ConsumerState<App> {
  final _observers = <NavigatorObserver>[_ClearMessages()];

  @override
  Widget build(BuildContext context) => _app(
    themeMode: ref.watch(prefsProvider.select((p) => p.themeMode)),
    observers: _observers,
    home: const AuthGate(),
  );
}

/// A message (and its "Desfazer") belongs to the screen that showed it, so it
/// goes away when another screen opens or closes. Sheets and dialogs do not
/// count. To show a message on the previous screen, pop first.
class _ClearMessages extends NavigatorObserver {
  void _clear(Route<Object?> route) {
    if (route is! PageRoute) return;
    final navigator = this.navigator;
    if (navigator == null) return;
    ScaffoldMessenger.maybeOf(navigator.context)?.removeCurrentSnackBar();
  }

  @override
  void didPush(Route<Object?> route, Route<Object?>? previousRoute) {
    if (previousRoute != null) _clear(route);
  }

  @override
  void didPop(Route<Object?> route, Route<Object?>? previousRoute) =>
      _clear(route);

  @override
  void didReplace({Route<Object?>? newRoute, Route<Object?>? oldRoute}) {
    if (newRoute != null) _clear(newRoute);
  }
}

MaterialApp _app({
  required Widget home,
  ThemeMode themeMode = ThemeMode.system,
  List<NavigatorObserver> observers = const [],
}) => MaterialApp(
  title: 'Vamos às Compras',
  debugShowCheckedModeBanner: false,
  theme: AppTheme.light(),
  darkTheme: AppTheme.dark(),
  themeMode: themeMode,
  locale: _locale,
  supportedLocales: const [_locale],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  navigatorObservers: observers,
  home: home,
  // Lines as wide as a computer screen are hard to read across.
  builder: (context, child) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1040),
        child: child,
      ),
    ),
  ),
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
