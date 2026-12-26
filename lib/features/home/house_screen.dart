import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_gate.dart';
import '../auth/house_setup_screen.dart';
import '../auth/online_action.dart';
import 'prefs.dart';

class HouseScreen extends ConsumerWidget {
  const HouseScreen({super.key});

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final pending = ref.read(pendingWritesProvider).value ?? false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sair da conta?'),
        content: Text(
          pending
              ? 'Ainda há mudanças esperando internet para serem enviadas. '
                    'Conecte antes de sair, para não arriscar perdê-las.'
              : 'Os dados da casa continuam guardados na nuvem.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Continuar aqui'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sair da conta'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) await signOut(context, ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final house = ref.watch(houseProvider).value;
    final me = ref.watch(currentUserProvider.select((u) => u.value?.uid));
    final local = ref.watch(sessionRepositoryProvider).isLocalOnly;
    final prefs = ref.watch(prefsProvider);
    final text = Theme.of(context).textTheme;
    final members = house?.members ?? const <String, String>{};
    final alone = members.length < 2;

    Widget title(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Semantics(header: true, child: Text(t, style: text.titleMedium)),
    );

    return Scaffold(
      appBar: AppBar(title: Text(house?.name ?? 'Casa')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (house != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(house.city, style: text.bodyMedium),
            ),
          if (local)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Text(
                'Este app está sem conexão com a nuvem: os dados ficam só '
                'neste aparelho e não dá para convidar outra pessoa. Para '
                'compartilhar, o app precisa ser instalado com o Firebase '
                'configurado.',
                style: text.bodyLarge,
              ),
            )
          else ...[
            title('Quem mora aqui'),
            for (final m in members.entries)
              ListTile(
                leading: CircleAvatar(
                  child: Text(
                    m.value.isEmpty
                        ? '?'
                        : m.value.characters.first.toUpperCase(),
                  ),
                ),
                title: Text(m.key == me ? '${m.value} (você)' : m.value),
              ),
            if (alone)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  'Convide quem mora com você. A lista e a despensa ficam '
                  'iguais nos dois celulares.',
                  style: text.bodyMedium,
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: FilledButton.icon(
                onPressed: () => showAppSheet<void>(
                  context,
                  title: 'Convidar para a casa',
                  builder: (_) => const _InviteSheet(),
                ),
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('Convidar'),
              ),
            ),
            if (alone && house != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: TextButton(
                  onPressed: () => showAppSheet<void>(
                    context,
                    title: 'Entrar em outra casa',
                    builder: (_) => const _JoinSheet(),
                  ),
                  child: const Text('Recebi um código'),
                ),
              ),
          ],
          title('Aparência'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('Sistema')),
                ButtonSegment(value: ThemeMode.light, label: Text('Claro')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Escuro')),
              ],
              selected: {prefs.themeMode},
              onSelectionChanged: (s) =>
                  ref.read(prefsProvider.notifier).change(themeMode: s.first),
            ),
          ),
          title('No mercado'),
          SwitchListTile.adaptive(
            title: const Text('Pedir o preço ao marcar'),
            subtitle: const Text('Dá para pular em cada item'),
            value: prefs.askPrice,
            onChanged: (v) =>
                ref.read(prefsProvider.notifier).change(askPrice: v),
          ),
          if (!local) ...[
            title('Conta'),
            ListTile(
              leading: const Icon(Icons.logout_rounded),
              title: const Text('Sair da conta'),
              onTap: () => _confirmSignOut(context, ref),
            ),
          ],
        ],
      ),
    );
  }
}

class _InviteSheet extends ConsumerStatefulWidget {
  const _InviteSheet();

  @override
  ConsumerState<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<_InviteSheet> with OnlineAction {
  String? _code;
  bool _copied = false;

  void _create() => run(() async {
    final code = await ref.read(sessionRepositoryProvider).createInvite();
    if (mounted) setState(() => _code = code);
  });

  Future<void> _share(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        text:
            'Entre na nossa casa no app Vamos às Compras. Crie sua conta, '
            'toque em "Tenho um código" e use: $_code (vale por 48 horas).',
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final code = _code;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Text(
          'Quem tiver o código entra na casa e pode ver e mudar tudo. Ele vale '
          'por 48 horas.',
          style: text.bodyLarge,
        ),
        failureText(context),
        if (code == null)
          BusyButton(busy: busy, label: 'Gerar código', onPressed: _create)
        else ...[
          SelectableText(
            code,
            key: const Key('invite-result'),
            textAlign: TextAlign.center,
            semanticsLabel: code.split('').join(' '),
            style: text.displaySmall!.copyWith(
              fontFamily: 'monospace',
              letterSpacing: 4,
            ),
          ),
          Builder(
            builder: (context) => FilledButton.icon(
              onPressed: () => _share(context),
              icon: Icon(Icons.adaptive.share_rounded),
              label: const Text('Compartilhar convite'),
            ),
          ),
          OutlinedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: code));
              setState(() => _copied = true);
            },
            icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded),
            label: Text(_copied ? 'Copiado' : 'Copiar'),
          ),
        ],
      ],
    );
  }
}

class _JoinSheet extends ConsumerStatefulWidget {
  const _JoinSheet();

  @override
  ConsumerState<_JoinSheet> createState() => _JoinSheetState();
}

class _JoinSheetState extends ConsumerState<_JoinSheet> with OnlineAction {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final navigator = Navigator.of(context);
    final ok = await run(
      () => ref.read(sessionRepositoryProvider).joinHouse(_code.text),
    );
    if (ok && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      Text(
        'Você passa a ver a casa de quem convidou. A lista e a despensa '
        'desta casa não vão junto.',
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      InviteCodeField(controller: _code, onSubmitted: _join),
      failureText(context),
      BusyButton(busy: busy, label: 'Entrar na casa', onPressed: _join),
    ],
  );
}
