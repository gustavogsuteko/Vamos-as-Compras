import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/brands.dart';
import '../../core/format.dart';
import '../../core/planner.dart';
import '../../data/providers.dart';
import '../../theme/app_theme.dart';
import '../../widgets/widgets.dart';
import 'item_form.dart';
import 'item_sheet.dart';
import 'movements_screen.dart';
import 'pantry_logic.dart';
import 'suggestions_sheet.dart';

class PantryScreen extends ConsumerStatefulWidget {
  const PantryScreen({super.key});

  @override
  ConsumerState<PantryScreen> createState() => _PantryScreenState();
}

class _PantryScreenState extends ConsumerState<PantryScreen> {
  final _search = TextEditingController();
  bool _onlyLow = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(String id) {
    final item = ref.read(pantryByIdProvider)[id];
    if (item != null) showPantryItemSheet(context, item);
  }

  /// One tap = one unit. Reads the stock now, not the one last painted.
  void _withdraw(String id) {
    final item = ref.read(pantryByIdProvider)[id];
    if (item == null) return;
    final step = quickStep(item.unit);
    if (item.qty < step) {
      showNotEnoughSheet(context, item);
    } else {
      PantryActions.of(ref).withdraw(context, item, step);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (ready, failed) = ref.watch(
      pantryProvider.select((p) => (p.hasValue, p.hasError)),
    );
    final isEmpty = ref.watch(pantryByIdProvider.select((m) => m.isEmpty));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Despensa'),
        actions: [
          IconButton(
            tooltip: 'Movimentações',
            onPressed: () => openMovements(context),
            icon: const Icon(Icons.history_rounded),
          ),
        ],
      ),
      floatingActionButton: ready && !isEmpty
          ? FloatingActionButton.extended(
              heroTag: 'pantry-add',
              onPressed: () => showPantryItemForm(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Novo item'),
            )
          : null,
      // The sync banner belongs to the home, above every tab.
      body: !ready
          ? failed
                ? EmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: 'Não deu para abrir a despensa',
                    message: 'Verifique a internet e tente de novo.',
                    action: FilledButton.tonal(
                      onPressed: () => ref.invalidate(pantryProvider),
                      child: const Text('Tentar de novo'),
                    ),
                  )
                : const Center(child: CircularProgressIndicator.adaptive())
          : isEmpty
          ? EmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'Sua despensa começa aqui',
              message:
                  'Adicione o que tem em casa ou deixe a próxima '
                  'compra preencher.',
              action: FilledButton.icon(
                onPressed: () => showPantryItemForm(context),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Adicionar item'),
              ),
            )
          : _content(),
    );
  }

  Widget _content() => CustomScrollView(
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    slivers: [
      SliverToBoxAdapter(child: _filters()),
      const SliverToBoxAdapter(child: _SuggestionsBar()),
      ListenableBuilder(
        listenable: _search,
        builder: (context, _) =>
            Consumer(builder: (context, ref, _) => _rows(ref)),
      ),
      // Keeps the last row clear of the floating button.
      const SliverToBoxAdapter(child: SizedBox(height: 96)),
    ],
  );

  Widget _filters() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListenableBuilder(
          listenable: _search,
          builder: (context, _) => TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Buscar na despensa',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Limpar busca',
                      onPressed: _search.clear,
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Consumer(
          builder: (context, ref, _) => Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Tudo'),
                selected: !_onlyLow,
                onSelected: (_) => setState(() => _onlyLow = false),
              ),
              ChoiceChip(
                label: Text('Acabando (${ref.watch(lowCountProvider)})'),
                selected: _onlyLow,
                onSelected: (_) => setState(() => _onlyLow = true),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _rows(WidgetRef ref) {
    final query = _search.text.trim();
    final filter = (query: query, onlyLow: _onlyLow);
    final rows = ref.watch(pantryRowsProvider(filter)).rows;
    if (rows.isEmpty) {
      return SliverToBoxAdapter(
        child: query.isEmpty
            ? const EmptyState(
                icon: Icons.check_circle_outline_rounded,
                title: 'Nada acabando',
                message: 'Tudo acima do mínimo por aqui.',
              )
            : EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Não achei "$query"',
                message: _onlyLow
                    ? 'Nenhum item acabando tem esse nome.'
                    : 'Quer colocar na despensa?',
                action: _onlyLow
                    ? null
                    : FilledButton.tonal(
                        onPressed: () =>
                            showPantryItemForm(context, initialName: query),
                        child: Text('Adicionar "$query"'),
                      ),
              ),
      );
    }
    final positions = {for (final (i, r) in rows.indexed) _keyOf(r): i};
    return SliverList.builder(
      itemCount: rows.length,
      findChildIndexCallback: (key) => positions[key],
      itemBuilder: (context, i) {
        final row = rows[i];
        final id = row.id;
        return id == null
            ? CategoryHeader(
                key: _keyOf(row),
                category: row.category,
                trailing: '${row.count}',
              )
            : PantryRow(
                key: _keyOf(row),
                itemId: id,
                onOpen: _open,
                onWithdraw: _withdraw,
              );
      },
    );
  }

  static ValueKey<String> _keyOf(PantryRowKey r) =>
      ValueKey(r.id == null ? 'category:${r.category}' : 'item:${r.id}');
}

class _SuggestionsBar extends ConsumerWidget {
  const _SuggestionsBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(
      pantrySuggestionsProvider.select((s) => s.value?.length ?? 0),
    );
    if (n == 0) return const SizedBox.shrink();
    final colors = Theme.of(context).extension<AppColors>()!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Material(
        color: colors.warningContainer,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          textColor: colors.onWarningContainer,
          iconColor: colors.onWarningContainer,
          leading: const Icon(Icons.shopping_basket_outlined),
          title: Text(n == 1 ? '1 item para comprar' : '$n itens para comprar'),
          subtitle: const Text('Revisar'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => showPantrySuggestions(context),
        ),
      ),
    );
  }
}

/// Watches only its own item, so a withdrawal repaints a single row.
class PantryRow extends ConsumerWidget {
  const PantryRow({
    super.key,
    required this.itemId,
    required this.onOpen,
    required this.onWithdraw,
  });

  final String itemId;
  final ValueChanged<String> onOpen, onWithdraw;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final endsSoon = ref.watch(
      consumptionProvider.select((use) => use[itemId]?.endsSoon ?? false),
    );
    // A record: compared by value, unlike the item, new at every snapshot.
    final shown = ref.watch(
      pantryByIdProvider.select((m) {
        final i = m[itemId];
        return i == null
            ? null
            : (
                name: i.name,
                unit: i.unit,
                qty: shownQty(i),
                target: i.targetQty,
                status: stockStatus(i, null),
                emoji: i.emoji,
                imageUrl: i.imageUrl,
                brand: i.qty > 0 ? i.brand : null,
              );
      }),
    );
    if (shown == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final brands = brandsOf(shown.brand);
    final status = shown.status == StockStatus.ok && endsSoon
        ? StockStatus.low
        : shown.status;
    final color = switch (status) {
      StockStatus.recount || StockStatus.ended => theme.colorScheme.error,
      StockStatus.low => theme.extension<AppColors>()!.warning,
      StockStatus.ok => theme.colorScheme.primary,
    };
    final step = quickStep(shown.unit);
    final amount = shown.target > 0
        ? '${formatQty(shown.qty)} de ${formatQty(shown.target, shown.unit)}'
        : formatQty(shown.qty, shown.unit);

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          shown.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium,
        ),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '$amount · '),
              TextSpan(
                text: status.label,
                style: TextStyle(color: color, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        if (brands.length == 1) Text('Marca: ${brands.single}'),
        if (brands.length > 1)
          Text(
            '${brands.length} marcas: ${brands.join(' e ')}',
            style: TextStyle(color: theme.extension<AppColors>()!.warning),
          ),
        if (shown.target > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: ExcludeSemantics(
              child: LinearProgressIndicator(
                value: (shown.qty / shown.target).clamp(0.0, 1.0),
                color: color,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                minHeight: 4,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
      ],
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 72),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => onOpen(itemId),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(
                  children: [
                    ProductAvatar(
                      name: shown.name,
                      emoji: shown.emoji,
                      imageUrl: shown.imageUrl,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: details),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Semantics(
              button: true,
              label: 'Retirar ${formatQty(step, shown.unit)} de ${shown.name}',
              onTap: () => onWithdraw(itemId),
              excludeSemantics: true,
              child: FilledButton.tonal(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(72, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: () => onWithdraw(itemId),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('−${formatQty(step)}'),
                    // No color of its own: it takes the button's.
                    const Text('Retirar', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
