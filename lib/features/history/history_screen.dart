import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import '../list/list_logic.dart' show itemsLabel;
import '../prices/prices_view.dart';
import '../receipt/receipt_flow_screen.dart';
import 'consumption_view.dart';
import 'history_logic.dart';
import 'purchase_screen.dart';

String shortDay(DateTime d) =>
    '${'${d.day}'.padLeft(2, '0')}/${'${d.month}'.padLeft(2, '0')}';

/// A purchase closed without any price is saved with zero.
String totalLabel(int cents) => cents == 0 ? 'Sem total' : formatCents(cents);

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Histórico'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ReceiptFlowScreen(),
              ),
            ),
            icon: const Icon(Icons.receipt_long_rounded),
            label: const Text('Ler cupom'),
          ),
        ],
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Compras'),
            Tab(text: 'Consumo'),
            Tab(text: 'Preços'),
          ],
        ),
      ),
      body: const TabBarView(
        children: [_Purchases(), ConsumptionView(), PricesView()],
      ),
    ),
  );
}

class _Purchases extends ConsumerWidget {
  const _Purchases();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final purchases = ref.watch(purchasesProvider);
    if (!purchases.hasValue && !purchases.hasError) {
      return const SizedBox.shrink();
    }
    final all = purchases.value ?? const <Purchase>[];
    final house = ref.watch(houseProvider).value;
    if (all.isEmpty) {
      return purchases.hasError
          ? const EmptyState(
              icon: Icons.cloud_off_rounded,
              title: 'Não foi possível abrir as compras',
              message: 'Confira a internet e abra o app de novo.',
            )
          : const EmptyState(
              icon: Icons.receipt_long_rounded,
              title: 'Nenhuma compra ainda',
              message: 'Seu histórico aparece depois da primeira compra.',
            );
    }
    final text = Theme.of(context).textTheme;
    final rows = <Object>[
      for (final m in purchasesByMonth(all).entries) ...[m, ...m.value],
    ];
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i];
        if (row is MapEntry<Month, List<Purchase>>) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
            child: Semantics(
              header: true,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text(row.key.long, style: text.titleMedium),
                  Text(totalLabel(totalOf(row.value)), style: text.titleMedium),
                ],
              ),
            ),
          );
        }
        final p = row as Purchase;
        final author = house?.nameOf(p.byUid, p.byName) ?? p.byName;
        return ListTile(
          key: ValueKey(p.id),
          title: Text(p.market.isEmpty ? 'Mercado não informado' : p.market),
          subtitle: Text(
            [
              shortDay(p.at),
              itemsLabel(p.items.length),
              if (author.isNotEmpty) author,
              if (p.source == PurchaseSource.receipt) 'cupom',
            ].join(' · '),
          ),
          trailing: Text(totalLabel(p.totalCents), style: text.labelLarge),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => PurchaseScreen(p))),
        );
      },
    );
  }
}
