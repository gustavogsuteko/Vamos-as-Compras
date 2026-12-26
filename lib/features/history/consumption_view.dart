import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import 'history_logic.dart';

/// A chart with fewer purchases than this says nothing.
const _enough = 3;

class ConsumptionView extends ConsumerStatefulWidget {
  const ConsumptionView({super.key});

  @override
  ConsumerState<ConsumptionView> createState() => _ConsumptionViewState();
}

class _ConsumptionViewState extends ConsumerState<ConsumptionView> {
  String? _itemId;

  @override
  Widget build(BuildContext context) {
    final purchases = ref.watch(purchasesProvider).value ?? const <Purchase>[];
    final movements = ref.watch(movementsProvider).value ?? const <Movement>[];
    final pantry = ref.watch(pantryProvider).value ?? const <PantryItem>[];
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    if (purchases.isEmpty && movements.isEmpty) {
      return const EmptyState(
        icon: Icons.insights_rounded,
        title: 'Ainda sem consumo',
        message:
            'Feche uma compra e registre as retiradas da despensa para ver a '
            'evolução mês a mês.',
      );
    }

    final months = lastMonths(DateTime.now());
    final byMonth = purchasesByMonth(purchases);
    final spent = [for (final m in months) totalOf(byMonth[m] ?? const [])];
    final missing = _enough - purchases.length;

    final moved = {for (final m in movements) m.pantryItemId};
    final products = [
      for (final p in pantry)
        if (moved.contains(p.id)) p,
    ];
    final selected =
        products.where((p) => p.id == _itemId).firstOrNull ??
        products.firstOrNull;
    final flow = selected == null
        ? const <MonthFlow>[]
        : flowByMonth(movements, selected.id, months);

    Widget title(String t, String help) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(t, style: text.titleMedium)),
          Text(help, style: text.bodySmall),
        ],
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        title('Gasto por mês', 'Total pago nas compras, últimos 6 meses'),
        if (missing > 0)
          Text(
            missing == 1
                ? 'Mais 1 compra e já dá para ver a evolução em gráfico.'
                : 'Mais $missing compras e já dá para ver a evolução em gráfico.',
            style: text.bodyMedium,
          )
        else
          _MonthBars(
            months: months,
            series: [
              (
                name: 'Gasto',
                color: colors.primary,
                values: [for (final c in spent) c / 100],
              ),
            ],
            label: (v) => formatCents((v * 100).round()),
          ),
        const SizedBox(height: 8),
        _MonthTable(
          headers: const ['Mês', 'Gasto'],
          rows: [
            for (final (i, m) in months.indexed)
              [m.long, spent[i] == 0 ? '–' : formatCents(spent[i])],
          ],
        ),
        title(
          'Comprado e retirado',
          'Por produto, com base nas movimentações recentes da despensa',
        ),
        if (selected == null)
          Text(
            'Registre retiradas na Despensa para ver o consumo de cada produto.',
            style: text.bodyMedium,
          )
        else ...[
          DropdownButtonFormField<String>(
            key: ValueKey('product:${selected.id}'),
            initialValue: selected.id,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Produto'),
            items: [
              for (final p in products)
                DropdownMenuItem(
                  value: p.id,
                  child: Text(p.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) => setState(() => _itemId = id),
          ),
          const SizedBox(height: 16),
          if (missing <= 0) ...[
            Wrap(
              spacing: 16,
              children: [
                _Legend(colors.primary, 'Comprado'),
                _Legend(colors.tertiary, 'Retirado'),
              ],
            ),
            const SizedBox(height: 8),
            _MonthBars(
              months: months,
              series: [
                (
                  name: 'Comprado',
                  color: colors.primary,
                  values: [for (final f in flow) f.bought],
                ),
                (
                  name: 'Retirado',
                  color: colors.tertiary,
                  values: [for (final f in flow) f.used],
                ),
              ],
              label: (v) => formatQty(v, selected.unit),
            ),
            const SizedBox(height: 8),
          ],
          _MonthTable(
            headers: ['Mês', 'Comprado', 'Retirado'],
            rows: [
              for (final f in flow)
                [
                  f.month.long,
                  f.bought == 0 ? '–' : formatQty(f.bought, selected.unit),
                  f.used == 0 ? '–' : formatQty(f.used, selected.unit),
                ],
            ],
          ),
        ],
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.color, this.label);
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 6),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

typedef _Series = ({String name, Color color, List<double> values});

/// Hidden from screen readers: the table below has the same numbers.
class _MonthBars extends StatelessWidget {
  const _MonthBars({
    required this.months,
    required this.series,
    required this.label,
  });

  final List<Month> months;
  final List<_Series> series;
  final String Function(double value) label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final top = series.expand((s) => s.values).fold(0.0, math.max);
    if (top == 0) return const SizedBox.shrink();
    const hidden = AxisTitles();
    return ExcludeSemantics(
      child: SizedBox(
        height: 180,
        child: BarChart(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 250),
          BarChartData(
            minY: 0,
            maxY: top * 1.1,
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: top / 2,
              getDrawingHorizontalLine: (_) =>
                  FlLine(color: colors.outlineVariant, strokeWidth: 1),
            ),
            titlesData: FlTitlesData(
              leftTitles: hidden,
              rightTitles: hidden,
              topTitles: hidden,
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 12 + MediaQuery.textScalerOf(context).scale(20),
                  getTitlesWidget: (x, _) => Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      months[x.toInt()].short,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ),
              ),
            ),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipColor: (_) => colors.inverseSurface,
                getTooltipItem: (group, _, rod, i) => BarTooltipItem(
                  '${series[i].name} em ${months[group.x].short}\n'
                  '${label(rod.toY)}',
                  theme.textTheme.bodySmall!.copyWith(
                    color: colors.onInverseSurface,
                  ),
                ),
              ),
            ),
            barGroups: [
              for (final (i, _) in months.indexed)
                BarChartGroupData(
                  x: i,
                  barsSpace: 2,
                  barRods: [
                    for (final s in series)
                      BarChartRodData(
                        toY: s.values[i],
                        color: s.color,
                        width: series.length == 1 ? 20 : 12,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(4),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthTable extends StatelessWidget {
  const _MonthTable({required this.headers, required this.rows});
  final List<String> headers;
  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget cell(String t, int column, TextStyle? style) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        t,
        textAlign: column == 0 ? TextAlign.start : TextAlign.end,
        style: style,
      ),
    );
    return Table(
      columnWidths: const {0: FlexColumnWidth(1.4)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          children: [
            for (final (c, h) in headers.indexed) cell(h, c, text.labelLarge),
          ],
        ),
        for (final r in rows)
          TableRow(
            children: [
              for (final (c, t) in r.indexed) cell(t, c, text.bodyMedium),
            ],
          ),
      ],
    );
  }
}
