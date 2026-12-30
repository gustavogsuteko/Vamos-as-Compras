import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/brands.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import '../pantry/pantry.dart';
import 'item_list_view.dart';
import 'item_sheet.dart';
import 'keep_awake.dart';
import 'list_logic.dart';
import 'quick_add_bar.dart';
import 'shopping_screen.dart';

void openShopping(BuildContext context) {
  // The tab has its own messenger, out of reach of the app's observer.
  ScaffoldMessenger.of(context).removeCurrentSnackBar();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => const KeepAwake(child: ShoppingScreen()),
    ),
  );
}

class ListScreen extends ConsumerWidget {
  const ListScreen({super.key});

  Future<void> _share(BuildContext context, WidgetRef ref) async {
    final items = ref.read(listProvider).value ?? const <ListItem>[];
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        text: listAsText(items, pantry: ref.read(pantryByIdProvider)),
        // Required on iPad, harmless elsewhere.
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  void _clearChecked(BuildContext context, WidgetRef ref) {
    final checked = [
      for (final i in ref.read(listProvider).value ?? const <ListItem>[])
        if (i.checked) i,
    ];
    if (checked.isEmpty) return;
    final repo = ref.read(houseRepositoryProvider)
      ..removeListItems([for (final i in checked) i.id]);
    showUndo(
      context,
      '${itemsLabel(checked.length)} fora da lista',
      () => repo.addListItems(checked),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totals = ref.watch(cartTotalsProvider);
    final toBuy = totals.count - totals.checked;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Lista de compras'),
            Text(
              '${itemsLabel(toBuy)} para comprar',
              key: const Key('list-count'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Ver o que falta na despensa',
            icon: const Icon(Icons.playlist_add_check_rounded),
            onPressed: () => showPantrySuggestions(context),
          ),
          Builder(
            builder: (context) => PopupMenuButton<VoidCallback>(
              tooltip: 'Mais opções',
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  enabled: toBuy > 0,
                  value: () => _share(context, ref),
                  child: const Text('Compartilhar como texto'),
                ),
                PopupMenuItem(
                  enabled: totals.checked > 0,
                  value: () => _clearChecked(context, ref),
                  child: const Text('Tirar os marcados da lista'),
                ),
              ],
            ),
          ),
        ],
      ),
      body: const _Body(),
      bottomNavigationBar: QuickAddBar(
        above: totals.count == 0
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: FilledButton.icon(
                  onPressed: () => openShopping(context),
                  icon: const Icon(Icons.shopping_cart_rounded),
                  label: Text(
                    totals.checked > 0
                        ? 'Continuar a compra (${totals.checked} de ${totals.count})'
                        : 'Ir às compras',
                  ),
                ),
              ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (ready, failed) = ref.watch(
      listProvider.select((l) => (l.hasValue, l.hasError && !l.hasValue)),
    );
    if (failed) {
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'Não foi possível abrir a lista',
        message: 'Confira a internet e tente de novo.',
        action: FilledButton(
          onPressed: () => ref.invalidate(listProvider),
          child: const Text('Tentar de novo'),
        ),
      );
    }
    if (!ready) return const SizedBox.shrink();
    final layout = ref.watch(
      listProvider.select((l) => ListLayout.of(l.value ?? const [])),
    );
    if (layout.rows.isEmpty) {
      return EmptyState(
        icon: Icons.checklist_rounded,
        title: 'Lista limpinha',
        message: 'O que está faltando em casa? Escreva aqui embaixo.',
        action: OutlinedButton(
          onPressed: () => showPantrySuggestions(context),
          child: const Text('Ver o que falta na despensa'),
        ),
      );
    }
    return ItemListView(
      layout: layout,
      itemBuilder: (id) => _Tile(key: ValueKey('i:$id'), id: id),
    );
  }
}

class _Tile extends ConsumerWidget {
  const _Tile({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(itemsByIdProvider.select((m) => rowSignature(m[id])));
    final item = ref.read(itemsByIdProvider)[id];
    if (item == null) return const SizedBox.shrink();
    final me = ref.watch(currentUserProvider.select((u) => u.value?.name));
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brand = brandNote(
      item,
      ref.watch(pantryByIdProvider.select((m) => m[item.pantryItemId])),
    );
    final detail = [
      if (brand.isNotEmpty) brand,
      if (item.addedByName.isNotEmpty && item.addedByName != me)
        item.addedByName,
      if (item.paidCents != null) formatCents(item.paidCents!),
    ].join(' · ');
    return Dismissible(
      key: ValueKey('swipe:$id'),
      direction: DismissDirection.endToStart,
      background: ColoredBox(
        color: colors.errorContainer,
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: 24),
            child: Icon(
              Icons.delete_outline_rounded,
              color: colors.onErrorContainer,
            ),
          ),
        ),
      ),
      // The row leaves when the data does, so the list never shows a gap.
      confirmDismiss: (_) async {
        removeItem(context, ref, item);
        return false;
      },
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: SizedBox.square(
              dimension: 48,
              child: Checkbox(
                value: item.checked,
                semanticLabel: '${item.name} comprado',
                onChanged: (_) => toggleItem(ref, id),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: () => showItemSheet(context, ref, id),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 4, 16, 4),
                  child: Row(
                    children: [
                      ProductAvatar(
                        name: item.name,
                        emoji: item.emoji,
                        imageUrl: item.imageUrl,
                        size: 40,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              style: theme.textTheme.bodyLarge!.copyWith(
                                decoration: item.checked
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: item.checked
                                    ? colors.onSurfaceVariant
                                    : null,
                              ),
                            ),
                            if (detail.isNotEmpty)
                              Text(detail, style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatQty(item.qty, item.unit),
                        style: theme.textTheme.labelLarge,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
