import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/brands.dart';
import '../../core/format.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import '../home/prefs.dart';
import 'checkout_screen.dart';
import '../pantry/pantry_logic.dart';
import 'item_list_view.dart';
import 'item_sheet.dart';
import 'list_logic.dart';
import 'quick_add_bar.dart';

/// Full-screen list for the market. Everything lives in the shared list, so
/// leaving this screen (or closing the app) loses nothing.
class ShoppingScreen extends ConsumerStatefulWidget {
  const ShoppingScreen({super.key});

  @override
  ConsumerState<ShoppingScreen> createState() => _ShoppingScreenState();
}

class _ShoppingScreenState extends ConsumerState<ShoppingScreen> {
  static const _settle = Duration(milliseconds: 600);
  final _lingering = <String, Timer>{};

  @override
  void dispose() {
    for (final t in _lingering.values) {
      t.cancel();
    }
    super.dispose();
  }

  Future<void> _toggle(String id) async {
    final item = ref.read(itemsByIdProvider)[id];
    if (item == null) return;
    _lingering.remove(id)?.cancel();
    if (!item.checked) {
      _lingering[id] = Timer(_settle, () {
        if (mounted) setState(() => _lingering.remove(id));
      });
    }
    setState(() {});
    toggleItem(ref, id);
    if (item.checked) return;
    showUndo(context, '${item.name} no carrinho', () {
      editItem(
        ref,
        id,
        (now) => now.copyWith(checked: false, checkedByName: () => null),
      );
    });
    if (item.paidCents == null && ref.read(prefsProvider).askPrice) {
      await askPrice(context, ref, id);
    }
  }

  void _finish() => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const CheckoutScreen()));

  @override
  Widget build(BuildContext context) {
    final totals = ref.watch(cartTotalsProvider);
    final askPriceOn = ref.watch(prefsProvider.select((p) => p.askPrice));
    final lingering = _lingering.keys.toSet();
    final layout = ref.watch(
      listProvider.select(
        (l) => ListLayout.of(l.value ?? const [], lingering: lingering),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('No mercado'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: FilledButton(
              key: const Key('shopping-finish'),
              onPressed: totals.checked == 0 ? null : _finish,
              child: const Text('Finalizar'),
            ),
          ),
          PopupMenuButton<bool>(
            tooltip: 'Opções da compra',
            onSelected: (v) =>
                ref.read(prefsProvider.notifier).change(askPrice: v),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                checked: askPriceOn,
                value: !askPriceOn,
                child: const Text('Pedir o preço ao marcar'),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          const SyncBanner(),
          _Totals(totals),
          Expanded(
            child: layout.rows.isEmpty
                ? const EmptyState(
                    icon: Icons.shopping_cart_outlined,
                    title: 'Nada na lista',
                    message: 'Vá adicionando enquanto anda.',
                  )
                : ItemListView(
                    layout: layout,
                    itemBuilder: (id) => _ShoppingTile(
                      key: ValueKey('i:$id'),
                      id: id,
                      onToggle: _toggle,
                    ),
                  ),
          ),
        ],
      ),
      bottomNavigationBar: QuickAddBar(
        above: totals.count > 0 && totals.checked == totals.count
            ? Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: FilledButton(
                  onPressed: _finish,
                  child: const Text('Tudo no carrinho! Conferir e finalizar'),
                ),
              )
            : null,
      ),
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals(this.totals);
  final CartTotals totals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final missing = totals.unpriced;
    final progress = '${totals.checked} de ${totals.count}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 12,
            children: [
              Text(
                formatCents(totals.cents),
                key: const Key('cart-total'),
                semanticsLabel: 'Total ${formatCents(totals.cents)}',
                style: theme.textTheme.displaySmall!.copyWith(
                  color: theme.colorScheme.secondary,
                ),
              ),
              Text(
                missing == 0 ? progress : '$progress · $missing sem preço',
                key: const Key('cart-progress'),
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
          const SizedBox(height: 8),
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: totals.count == 0 ? 0 : totals.checked / totals.count,
            ),
          ),
        ],
      ),
    );
  }
}

class _ShoppingTile extends ConsumerWidget {
  const _ShoppingTile({super.key, required this.id, required this.onToggle});
  final String id;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(itemsByIdProvider.select((m) => rowSignature(m[id])));
    final item = ref.read(itemsByIdProvider)[id];
    if (item == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final qty = formatQty(item.qty, item.unit);
    final paid = item.paidCents;
    final by = item.checked ? item.checkedByName ?? '' : '';
    final brand = brandNote(
      item,
      ref.watch(pantryByIdProvider.select((m) => m[item.pantryItemId])),
    );
    final detail = [
      if (brand.isNotEmpty) brand,
      if (paid != null && item.qty > 0 && item.qty != 1)
        '${formatCents((paid / item.qty).round())} por ${item.unit}',
      if (by.isNotEmpty) by,
    ].join(' · ');
    final toggle = Semantics(
      checked: item.checked,
      label: [
        item.name,
        qty,
        if (brand.isNotEmpty) brand,
        item.checked ? 'no carrinho' : 'a comprar',
        if (by.isNotEmpty) 'marcado por $by',
      ].join(', '),
      onTap: () => onToggle(id),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => onToggle(id),
        onLongPress: () => showItemSheet(context, ref, id),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
            child: Row(
              children: [
                Icon(
                  item.checked
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 32,
                  color: item.checked ? colors.primary : colors.outline,
                ),
                const SizedBox(width: 12),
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
                          color: item.checked ? colors.onSurfaceVariant : null,
                        ),
                      ),
                      if (detail.isNotEmpty)
                        Text(detail, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final quantity = TextButton(
      key: ValueKey('qty:$id'),
      onPressed: () => showItemSheet(context, ref, id),
      style: TextButton.styleFrom(
        minimumSize: const Size(56, 64),
        padding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      child: Text(qty, semanticsLabel: 'Quantidade de ${item.name}: $qty'),
    );
    final price = Padding(
      padding: const EdgeInsets.only(right: 8, left: 4),
      child: TextButton(
        key: ValueKey('price:$id'),
        onPressed: () => askPrice(context, ref, id),
        style: TextButton.styleFrom(
          minimumSize: const Size(72, 64),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          foregroundColor: colors.secondary,
        ),
        child: Text(
          paid == null ? r'R$ +' : formatCents(paid),
          semanticsLabel: paid == null
              ? 'Informar preço de ${item.name}'
              : 'Preço de ${item.name}: ${formatCents(paid)}',
        ),
      ),
    );

    // With large text (or a narrow phone) the name needs the whole line.
    final scale = MediaQuery.textScalerOf(context).scale(17) / 17;
    if (MediaQuery.sizeOf(context).width < 320 * scale) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          toggle,
          Wrap(alignment: WrapAlignment.end, children: [quantity, price]),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: toggle),
        quantity,
        price,
      ],
    );
  }
}
