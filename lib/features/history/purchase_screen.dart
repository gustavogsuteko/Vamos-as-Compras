import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../list/list_logic.dart' show itemsLabel;
import 'history_logic.dart';
import 'history_screen.dart' show totalLabel;

/// Everything that was bought in one trip. Purchases never change.
class PurchaseScreen extends StatelessWidget {
  const PurchaseScreen(this.purchase, {super.key});
  final Purchase purchase;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = purchase;
    final sum = p.items.fold(0, (s, i) => s + (i.totalCents ?? 0));
    final unpriced = p.items.where((i) => i.totalCents == null).length;
    final difference = p.totalCents - sum;
    return Scaffold(
      appBar: AppBar(title: Text(p.market.isEmpty ? 'Compra' : p.market)),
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
                      if (p.byName.isNotEmpty) 'por ${p.byName}',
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
