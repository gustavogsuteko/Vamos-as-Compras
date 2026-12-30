import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/brands.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/planner.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import 'item_form.dart';
import 'movements_screen.dart';
import 'pantry_logic.dart';

/// [host] must outlive the sheet: "Desfazer" is shown on it.
Future<void> showPantryItemSheet(BuildContext host, PantryItem item) =>
    showAppSheet<void>(
      host,
      title: item.name,
      builder: (_) => PantryItemSheet(host: host, itemId: item.id),
    );

/// Asked when someone takes more than the app believes there is.
Future<void> showNotEnoughSheet(BuildContext host, PantryItem item) =>
    showAppSheet<void>(
      host,
      title: item.qty < 0
          ? 'Confira a contagem'
          : item.qty == 0
          ? 'Aqui consta zero'
          : 'Constam só ${formatQty(item.qty, item.unit)}',
      builder: (_) => _NotEnough(host: host, itemId: item.id),
    );

const _negativeExplained =
    'Foram registradas mais retiradas do que havia, talvez nos dois '
    'celulares ao mesmo tempo. Confira a contagem.';

class _NotEnough extends ConsumerWidget {
  const _NotEnough({required this.host, required this.itemId});
  final BuildContext host;
  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(pantryByIdProvider.select((m) => m[itemId]));
    if (item == null) return const _Gone();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (item.qty < 0) ...[
          const Text(_negativeExplained),
          const SizedBox(height: 8),
        ],
        Text('Quanto há de ${item.name} em casa agora?'),
        const SizedBox(height: 12),
        CountField(host: host, item: item, autofocus: true),
        if (item.qty > 0) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () {
              final actions = PantryActions.of(ref);
              Navigator.pop(context);
              if (host.mounted) actions.withdraw(host, item, item.qty);
            },
            child: Text('Retirar ${formatQty(item.qty, item.unit)}'),
          ),
        ],
      ],
    );
  }
}

class _Gone extends StatelessWidget {
  const _Gone();
  @override
  Widget build(BuildContext context) =>
      const Text('Este item não está mais na despensa.');
}

/// "Contei e tem X".
class CountField extends ConsumerStatefulWidget {
  const CountField({
    super.key,
    required this.host,
    required this.item,
    this.autofocus = false,
  });
  final BuildContext host;
  final PantryItem item;
  final bool autofocus;

  @override
  ConsumerState<CountField> createState() => _CountFieldState();
}

class _CountFieldState extends ConsumerState<CountField> {
  final _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final counted = parseQty(_text.text);
    if (counted == null) {
      setState(() => _error = 'Digite um número, como 2 ou 1,5');
      return;
    }
    // The other phone may have moved the stock while this sheet was open.
    final item = ref.read(pantryByIdProvider)[widget.item.id] ?? widget.item;
    final actions = PantryActions.of(ref);
    Navigator.pop(context);
    if (widget.host.mounted) actions.count(widget.host, item, counted);
  }

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: TextField(
          controller: _text,
          autofocus: widget.autofocus,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          decoration: InputDecoration(
            labelText: 'Contei e tem',
            suffixText: widget.item.unit,
            errorText: _error,
          ),
        ),
      ),
      const SizedBox(width: 12),
      FilledButton.tonal(
        style: FilledButton.styleFrom(minimumSize: const Size(64, 56)),
        onPressed: _submit,
        child: const Text('Corrigir'),
      ),
    ],
  );
}

class PantryItemSheet extends ConsumerStatefulWidget {
  const PantryItemSheet({super.key, required this.host, required this.itemId});
  final BuildContext host;
  final String itemId;

  @override
  ConsumerState<PantryItemSheet> createState() => _PantryItemSheetState();
}

class _PantryItemSheetState extends ConsumerState<PantryItemSheet> {
  double? _qty;

  void _closeThen(void Function(BuildContext host) action) {
    Navigator.pop(context);
    if (widget.host.mounted) action(widget.host);
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(pantryByIdProvider.select((m) => m[widget.itemId]));
    if (item == null) return const _Gone();
    final use =
        ref.watch(consumptionProvider.select((m) => m[widget.itemId])) ??
        Consumption.none;
    final actions = PantryActions.of(ref);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final qty = _qty ?? quickStep(item.unit);
    final tooMuch = qty > item.qty;
    final credit = item.imageUrl == null ? null : item.imageCredit;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            ProductAvatar(
              name: item.name,
              emoji: item.emoji,
              imageUrl: item.imageUrl,
              size: 72,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Em casa: ${formatQty(shownQty(item), item.unit)}',
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    'Mínimo ${formatQty(item.minQty)} · '
                    'Meta ${formatQty(item.targetQty, item.unit)}',
                  ),
                  if (item.preferredBrand case final preferred?)
                    Text('Marca preferida: $preferred'),
                ],
              ),
            ),
          ],
        ),
        if (item.qty > 0) _BrandsAtHome(item),
        // The photo's licence requires the credit to be visible.
        if (credit != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SelectableText(credit, style: theme.textTheme.bodySmall),
          ),
        const SizedBox(height: 8),
        Text(describeConsumption(item, use), style: muted),
        const Divider(height: 32),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            QtyStepper(
              key: ValueKey('withdraw:${item.id}'),
              value: qty,
              unit: item.unit,
              min: allowsFraction(item.unit) ? 0.1 : 1,
              step: allowsFraction(item.unit) ? 0.1 : null,
              itemName: item.name,
              onChanged: (v) => setState(() => _qty = v),
            ),
            FilledButton.icon(
              onPressed: tooMuch
                  ? null
                  : () => _closeThen((h) => actions.withdraw(h, item, qty)),
              icon: const Icon(Icons.remove_rounded),
              label: Text('Retirar ${formatQty(qty, item.unit)}'),
            ),
          ],
        ),
        if (tooMuch)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              item.qty < 0
                  ? _negativeExplained
                  : item.qty == 0
                  ? 'Aqui consta zero. Se ainda há, corrija a contagem.'
                  : 'Constam só ${formatQty(item.qty, item.unit)}. Se há '
                        'mais, corrija a contagem.',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        const SizedBox(height: 16),
        CountField(host: widget.host, item: item),
        const Divider(height: 32),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: () =>
                  _closeThen((h) => showPantryItemForm(h, item: item)),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Editar'),
            ),
            TextButton.icon(
              onPressed: () => _closeThen((h) => openMovements(h, item: item)),
              icon: const Icon(Icons.history_rounded),
              label: const Text('Movimentações'),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              onPressed: () => _closeThen((h) => actions.delete(h, item)),
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Excluir'),
            ),
          ],
        ),
      ],
    );
  }
}

class _BrandsAtHome extends ConsumerWidget {
  const _BrandsAtHome(this.item);
  final PantryItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brands = brandsOf(item.brand);
    if (brands.isEmpty) return const SizedBox.shrink();
    if (brands.length == 1) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text('Marca em casa: ${brands.single}'),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(
            'Há ${brands.length} marcas em casa: cuidado para não misturar. '
            'Quando uma acabar, toque no X.',
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final b in brands)
                InputChip(
                  label: Text(b),
                  deleteButtonTooltipMessage: 'Acabou $b',
                  onDeleted: () =>
                      ref.read(houseRepositoryProvider).savePantryItem(
                        item.copyWith(
                          brand: () =>
                              joinBrands(brands.where((other) => other != b)),
                        ),
                        isNew: false,
                      ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

String describeConsumption(PantryItem item, Consumption use) {
  if (use.hasForecast) {
    final rate =
        'Média de ${describeRate(use.perDay!, item.unit)}, em '
        '${use.observedDays} dias.';
    return item.qty <= 0 ? rate : '$rate ${describeDaysLeft(use.daysLeft!)}.';
  }
  return use.withdrawalDays == 0
      ? 'Sem retiradas registradas: ainda não dá para prever quando acaba.'
      : 'Pouco histórico para prever quando acaba: é preciso retirar em '
            '$minWithdrawalDays dias diferentes, ao longo de '
            '$minObservedDays dias.';
}
