import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../core/planner.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import 'pantry_logic.dart';

/// What is missing at home, preselected, for review before going to the list.
Future<void> showPantrySuggestions(BuildContext context) => showAppSheet<void>(
  context,
  title: 'Acabando em casa',
  scrollable: false,
  builder: (_) => PantrySuggestionsSheet(host: context),
);

class PantrySuggestionsSheet extends ConsumerStatefulWidget {
  const PantrySuggestionsSheet({super.key, required this.host});
  final BuildContext host;

  @override
  ConsumerState<PantrySuggestionsSheet> createState() =>
      _PantrySuggestionsSheetState();
}

class _PantrySuggestionsSheetState
    extends ConsumerState<PantrySuggestionsSheet> {
  // Only what the person changed: the suggestions stay live, so an item that
  // someone else has just put on the list leaves this sheet by itself.
  final _unselected = <String>{};
  final _edited = <String, double>{};

  double _qtyOf(PurchaseSuggestion s) => _edited[s.item.id] ?? s.qty;

  void _add(List<PurchaseSuggestion> chosen) {
    final repo = ref.read(houseRepositoryProvider);
    final list = ref.read(listProvider).value ?? const <ListItem>[];
    final me = ref.read(currentUserProvider).value?.name ?? '';
    final container = ProviderScope.containerOf(context, listen: false);
    final now = DateTime.now();

    final added = <ListItem>[];
    final increased = <String, double>{};
    for (final s in chosen) {
      final qty = _qtyOf(s);
      final line = list
          .where((l) => !l.checked && isSameProduct(l, s.item))
          .firstOrNull;
      if (line != null) {
        // Same product, same line: add up instead of duplicating.
        repo.updateListItem(
          line,
          line.copyWith(
            qty: cleanQty(line.qty + qty),
            pantryItemId: () => s.item.id,
          ),
        );
        increased[line.id] = qty;
      } else {
        added.add(
          ListItem(
            id: repo.newId(),
            name: s.item.name,
            category: s.item.category,
            unit: s.item.unit,
            qty: qty,
            emoji: s.item.emoji,
            imageUrl: s.item.imageUrl,
            pantryItemId: s.item.id,
            addedByName: me,
            createdAt: now,
          ),
        );
      }
    }
    if (added.isNotEmpty) repo.addListItems(added);

    Navigator.pop(context);
    if (!widget.host.mounted) return;
    final n = chosen.length;
    showUndo(
      widget.host,
      n == 1 ? '1 item foi para a lista' : '$n itens foram para a lista',
      () {
        if (added.isNotEmpty) {
          repo.removeListItems([for (final i in added) i.id]);
        }
        final current = container.read(listProvider).value ?? const [];
        for (final line in current) {
          final qty = increased[line.id];
          if (qty == null) continue;
          final before = cleanQty(line.qty - qty);
          // Someone lowered it meanwhile: their choice stands.
          if (before <= 0) continue;
          repo.updateListItem(line, line.copyWith(qty: before));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = ref.watch(pantrySuggestionsProvider);
    final value = suggestions.value;
    if (value == null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: suggestions.hasError
            ? const Text('Não deu para ler a despensa agora. Tente de novo.')
            : const Center(
                heightFactor: 1,
                child: CircularProgressIndicator.adaptive(),
              ),
      );
    }
    if (value.isEmpty) {
      final empty = ref.watch(pantryByIdProvider.select((m) => m.isEmpty));
      return EmptyState(
        icon: Icons.inventory_2_outlined,
        title: empty ? 'Sua despensa está vazia' : 'Nada para sugerir',
        message: empty
            ? 'Cadastre o que há em casa para receber sugestões de compra.'
            : 'O que está acabando já está na lista, ou ainda há o bastante '
                  'em casa.',
      );
    }
    final chosen = [
      for (final s in value)
        if (!_unselected.contains(s.item.id)) s,
    ];
    final n = chosen.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: ListView.builder(
            // Shrinks for a few items; many must not be laid out at once.
            shrinkWrap: value.length <= 8,
            itemCount: value.length,
            itemBuilder: (context, i) => _row(context, value[i]),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: n == 0 ? null : () => _add(chosen),
          child: Text(switch (n) {
            0 => 'Escolha ao menos um item',
            1 => 'Adicionar 1 item',
            _ => 'Adicionar $n itens',
          }),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, PurchaseSuggestion s) {
    final theme = Theme.of(context);
    final id = s.item.id;
    final selected = !_unselected.contains(id);
    return Column(
      key: ValueKey(id),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: selected,
          onChanged: (v) =>
              setState(() => v! ? _unselected.remove(id) : _unselected.add(id)),
          controlAffinity: ListTileControlAffinity.leading,
          secondary: ProductAvatar(
            name: s.item.name,
            emoji: s.item.emoji,
            imageUrl: s.item.imageUrl,
          ),
          title: Text(s.item.name),
          subtitle: Text(
            s.reason,
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        if (selected)
          Padding(
            padding: const EdgeInsets.only(left: 48, bottom: 8),
            child: QtyStepper(
              key: ValueKey('qty:$id'),
              value: _qtyOf(s),
              unit: s.item.unit,
              min: allowsFraction(s.item.unit) ? 0.1 : 1,
              itemName: s.item.name,
              onChanged: (v) => setState(() => _edited[id] = v),
            ),
          ),
      ],
    );
  }
}
