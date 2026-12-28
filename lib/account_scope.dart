import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/backend.dart';
import 'data/providers.dart';

/// Starts the whole app again, with empty providers and no open screens, when
/// the account changes. Providers keep their last value while they reload, so
/// without this the next person to sign in on the same device would briefly
/// see the previous house.
class AccountScope extends StatefulWidget {
  const AccountScope({super.key, required this.backend});
  final Backend backend;

  @override
  State<AccountScope> createState() => _AccountScopeState();
}

class _AccountScopeState extends State<AccountScope> {
  int _account = 0;

  @override
  Widget build(BuildContext context) => ProviderScope(
    key: ValueKey(_account),
    overrides: [backendProvider.overrideWithValue(widget.backend)],
    child: Consumer(
      builder: (context, ref, child) {
        ref.listen(currentUserProvider, (before, now) {
          final uid = before?.value?.uid;
          if (uid != null && !now.isLoading && now.value?.uid != uid) {
            setState(() => _account++);
          }
        });
        return child!;
      },
      child: const App(),
    ),
  );
}
