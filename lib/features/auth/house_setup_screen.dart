import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import 'auth_gate.dart';
import 'online_action.dart';

/// First access: create the house or join the one that already exists.
class HouseSetupScreen extends ConsumerStatefulWidget {
  const HouseSetupScreen({super.key});

  @override
  ConsumerState<HouseSetupScreen> createState() => _HouseSetupScreenState();
}

class _HouseSetupScreenState extends ConsumerState<HouseSetupScreen>
    with OnlineAction {
  final _name = TextEditingController(text: 'Nossa casa');
  final _city = TextEditingController(text: 'Curitiba');
  final _code = TextEditingController();
  bool _joining = false;

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    final session = ref.read(sessionRepositoryProvider);
    final city = _city.text.trim();
    // The gate opens the app when the new house arrives.
    run(
      () => _joining
          ? session.joinHouse(_code.text)
          : session.createHouse(
              _name.text.trim(),
              city: city.isEmpty ? 'Curitiba' : city,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        actions: [
          TextButton(
            onPressed: () => signOut(context, ref),
            child: const Text('Sair'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Como quer começar?', style: text.titleLarge),
                  const SizedBox(height: 16),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: false, label: Text('Criar casa')),
                      ButtonSegment(
                        value: true,
                        label: Text('Tenho um código'),
                      ),
                    ],
                    selected: {_joining},
                    onSelectionChanged: (s) => setState(() {
                      _joining = s.first;
                      failure = null;
                    }),
                  ),
                  const SizedBox(height: 24),
                  if (_joining) ...[
                    Text(
                      'Quem já usa o app encontra o convite na aba Casa.',
                      style: text.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    InviteCodeField(controller: _code, onSubmitted: _submit),
                  ] else ...[
                    TextField(
                      key: const Key('house-name'),
                      controller: _name,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Nome da casa',
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _city,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(labelText: 'Cidade'),
                      onSubmitted: (_) => _submit(),
                    ),
                  ],
                  const SizedBox(height: 16),
                  failureText(context),
                  const SizedBox(height: 16),
                  BusyButton(
                    key: const Key('house-submit'),
                    busy: busy,
                    label: _joining ? 'Entrar na casa' : 'Criar casa',
                    onPressed: _submit,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Este passo precisa de internet.',
                    textAlign: TextAlign.center,
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Accepts pasted codes with spaces, dashes and any letter case.
class InviteCodeField extends StatelessWidget {
  const InviteCodeField({
    super.key,
    required this.controller,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('invite-code'),
    controller: controller,
    autocorrect: false,
    enableSuggestions: false,
    textCapitalization: TextCapitalization.characters,
    textInputAction: TextInputAction.done,
    style: const TextStyle(fontFamily: 'monospace', letterSpacing: 2),
    decoration: const InputDecoration(labelText: 'Código do convite'),
    onSubmitted: (_) => onSubmitted(),
  );
}
