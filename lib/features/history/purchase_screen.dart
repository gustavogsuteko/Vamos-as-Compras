import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../data/providers.dart';
import '../home/tab_messenger.dart';
import '../list/list_logic.dart' show itemsLabel;
import 'history_logic.dart';
import 'history_screen.dart' show totalLabel;

/// Everything that was bought in one trip. A purchase never changes; it can
/// only be deleted as a whole.
class PurchaseScreen extends ConsumerWidget {
  const PurchaseScreen(this.purchase, {super.key});
  final Purchase purchase;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Excluir esta compra?'),
        content: const Text(
          'O estoque volta ao que era antes desta compra. Ela sai do histórico '
          'nos celulares da casa, e os itens não voltam para a lista. Não dá '
          'para desfazer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Manter compra'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Excluir compra'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    ref.read(houseRepositoryProvider).voidPurchase(purchase);
    final messenger = ref.read(tabMessengerProvider);
    Navigator.of(context).pop();
    messenger.show('Compra excluída.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final p = purchase;
    final author =
        ref.watch(houseProvider).value?.nameOf(p.byUid, p.byName) ?? p.byName;
    final sum = p.items.fold(0, (s, i) => s + (i.totalCents ?? 0));
    final unpriced = p.items.where((i) => i.totalCents == null).length;
    final difference = p.totalCents - sum;
    return Scaffold(
      appBar: AppBar(
        title: Text(p.market.isEmpty ? 'Compra' : p.market),
        actions: [
          IconButton(
            tooltip: 'Excluir compra',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: () => _delete(context, ref),
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.only(bottom: 32),
        itemCount: p.items.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(totalLabel(p.totalCents), style: text.displaySmall),
                  Text(
                    [
                      '${p.at.day} de ${Month.of(p.at).long.toLowerCase()}',
                      itemsLabel(p.items.length),
                      if (author.isNotEmpty) 'por $author',
                    ].join(' · '),
                    style: text.bodyMedium,
                  ),
                  if (unpriced > 0)
                    Text(
                      '${itemsLabel(unpriced)} sem preço informado',
                      style: text.bodyMedium,
                    ),
                  if (unpriced == 0 && difference != 0 && p.totalCents > 0)
                    Text(
                      difference < 0
                          ? 'Desconto de ${formatCents(-difference)} sobre a '
                                'soma dos itens'
                          : '${formatCents(difference)} além da soma dos itens',
                      style: text.bodyMedium,
                    ),
                ],
              ),
            );
          }
          final item = p.items[i - 1];
          final each = item.unitCents;
          return ListTile(
            title: Text(item.name),
            subtitle: Text(
              [
                ?item.brand,
                formatQty(item.qty, item.unit),
                if (each != null && item.qty != 1)
                  '${formatCents(each)} por ${item.unit}',
              ].join(' · '),
            ),
            trailing: Text(
              item.totalCents == null
                  ? 'sem preço'
                  : formatCents(item.totalCents!),
              style: item.totalCents == null ? text.bodySmall : text.labelLarge,
            ),
          );
        },
      ),
    );
  }
}
