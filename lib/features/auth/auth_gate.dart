import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/repositories.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import '../home/home_shell.dart';
import 'house_setup_screen.dart';
import 'sign_in_screen.dart';

/// Decides what opens: sign-in, house choice or the app. The house providers
/// are only valid under [HomeShell].
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (!user.hasValue) {
      if (!user.hasError) return const _Opening();
      final error = user.error;
      return Scaffold(
        body: SafeArea(
          child: EmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'Não foi possível abrir sua conta',
            message: error is AppFailure
                ? error.message
                : 'Confira a internet e tente de novo.',
            action: Column(
              children: [
                FilledButton(
                  onPressed: () => ref.invalidate(currentUserProvider),
                  child: const Text('Tentar de novo'),
                ),
                TextButton(
                  onPressed: () => signOut(context, ref),
                  child: const Text('Sair da conta'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final value = user.value;
    if (value == null) return const SignInScreen();
    if (value.houseId == null) return const HouseSetupScreen();
    // A new house starts from a clean screen.
    return HomeShell(key: ValueKey(value.houseId));
  }
}

Future<void> signOut(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(sessionRepositoryProvider).signOut();
  } on AppFailure catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

class _Opening extends StatelessWidget {
  const _Opening();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Text(
        'Vamos às Compras',
        style: Theme.of(context).textTheme.titleLarge,
      ),
    ),
  );
}
