import 'dart:convert';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import 'price_stats.dart';

final priceStatsProvider = Provider<PriceStats>(
  (ref) => PriceStats(ref.watch(purchasesProvider).value ?? const []),
);

/// (name, address) of each market in `mercados.json`.
final _marketSitesProvider = FutureProvider<List<(String, String)>>((
  ref,
) async {
  final json = await rootBundle.loadString('assets/data/mercados.json');
  return [
    for (final m in jsonDecode(json) as List)
      (m['nome'] as String, m['site'] as String),
  ];
});

const _officialSites = [
  ('Menor Preço (Nota Paraná)', 'https://menorpreco.notaparana.pr.gov.br/'),
  (
    'Clique Economia (Prefeitura de Curitiba)',
    'https://www.curitiba.pr.gov.br/servicos/clique-economia-site/751',
  ),
];

final _dayFormat = DateFormat('dd/MM/yy');

/// "12/12/26", plus "antigo" after 30 days so nobody trusts a stale price.
String _dated(DateTime at) {
  final old = DateTime.now().difference(at) > const Duration(days: 30);
  return '${_dayFormat.format(at)}${old ? ' (antigo)' : ''}';
}

String _items(int n) => n == 1 ? '1 item' : '$n itens';

/// Tab body: has no Scaffold of its own.
class PricesView extends ConsumerStatefulWidget {
  const PricesView({super.key});

  @override
  ConsumerState<PricesView> createState() => _PricesViewState();
}

class _PricesViewState extends ConsumerState<PricesView> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final purchases = ref.watch(purchasesProvider);
    if (!purchases.hasValue) {
      return purchases.hasError
          ? const EmptyState(
              icon: Icons.error_outline,
              title: 'Não deu para carregar os preços',
              message: 'Feche e abra esta tela para tentar de novo.',
            )
          : const Center(child: CircularProgressIndicator());
    }
    final stats = ref.watch(priceStatsProvider);
    if (stats.products.isEmpty) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: const [
          EmptyState(
            icon: Icons.sell_outlined,
            title: 'Ainda não há preços',
            message:
                'Os preços daqui são os que a casa pagou. Ao fechar uma '
                'compra, informe o mercado e os valores, ou use a foto do '
                'cupom. O app não inventa preços.',
          ),
          _Sites(),
        ],
      );
    }

    final found = stats.search(_query);
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(child: _BestMarket(stats)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Buscar produto já comprado',
              ),
            ),
          ),
        ),
        if (found.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Nenhum preço para essa busca. Só aparecem produtos comprados '
                'com o valor informado.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        SliverList.builder(
          itemCount: found.length,
          itemBuilder: (context, i) => _ProductTile(found[i]),
        ),
        const SliverToBoxAdapter(child: _Sites()),
        const SliverPadding(padding: EdgeInsets.only(bottom: 96)),
      ],
    );
  }
}

class _BestMarket extends ConsumerWidget {
  const _BestMarket(this.stats);
  final PriceStats stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(listProvider).value ?? const <ListItem>[];
    final pending = [
      for (final i in list)
        if (!i.checked) i,
    ];
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Onde sai mais barato', style: text.titleMedium),
            const SizedBox(height: 8),
            if (pending.isEmpty)
              const Text('Não há itens a comprar na lista.')
            else
              ..._result(context, stats.compare(pending)),
          ],
        ),
      ),
    );
  }

  List<Widget> _result(BuildContext context, ListComparison c) {
    final text = Theme.of(context).textTheme;
    if (c.isEmpty) {
      return const [
        Text(
          'Nenhum item da sua lista tem preço dos últimos 90 dias com o '
          'mercado informado.',
        ),
      ];
    }
    final best = c.best;
    return [
      if (c.ranked.isEmpty)
        const Text(
          'Ainda não dá para comparar: falta o preço de um mesmo item '
          'em pelo menos dois mercados.',
        )
      else ...[
        Text(
          best == null
              ? 'Empate nos itens comparados'
              : c.isWeak
              ? 'Poucos preços para recomendar um mercado'
              : best.market,
          style: text.headlineSmall,
        ),
        Text(
          'Comparação com ${c.commonItems.length} de '
          '${_items(c.totalItems)} da lista, pelo último preço pago em cada '
          'mercado.',
        ),
        const SizedBox(height: 8),
        for (final q in c.ranked)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(q.market),
            subtitle: Text('Preços de ${_period(q)}'),
            trailing: Text(formatCents(q.costCents), style: text.titleMedium),
          ),
        Text(
          'Itens comparados: ${c.commonItems.join(', ')}.',
          style: text.bodySmall,
        ),
      ],
      if (c.others.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          'Fora da comparação, por ter poucos preços em comum: '
          '${c.others.map((q) => '${q.market} (${q.covered} de '
              '${c.totalItems})').join(', ')}.',
          style: text.bodySmall,
        ),
      ],
    ];
  }

  static String _period(MarketQuote q) {
    final from = _dated(q.oldest), to = _dated(q.newest);
    return from == to ? from : '$from a $to';
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile(this.product);
  final ProductPrices product;

  @override
  Widget build(BuildContext context) {
    final last = product.points.last;
    return ListTile(
      title: Text(product.name),
      subtitle: Text(
        '${last.market.isEmpty ? 'Mercado não informado' : last.market}'
        ' · ${_dated(last.at)}',
      ),
      trailing: Text(
        formatRate(last.rate, product.unit),
        style: Theme.of(context).textTheme.titleSmall,
      ),
      onTap: () => showAppSheet<void>(
        context,
        title: product.name,
        builder: (_) => PriceHistory(product),
      ),
    );
  }
}

/// Evolution and per-market numbers of one product.
class PriceHistory extends StatelessWidget {
  const PriceHistory(this.product, {super.key});
  final ProductPrices product;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final unit = product.unit;
    final points = product.points;
    final missing = 3 - points.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (missing > 0)
          Text(
            missing == 1
                ? 'Mais 1 compra e já dá para ver a evolução.'
                : 'Mais $missing compras e já dá para ver a evolução.',
          )
        else ...[
          Text(
            'Preço por ${_displayUnit(unit)}, todos os mercados',
            style: text.bodySmall,
          ),
          const SizedBox(height: 8),
          SizedBox(height: 180, child: _PriceChart(product)),
        ],
        for (final m in product.markets)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(m.market),
            subtitle: Text(
              [
                'Último em ${_dated(m.lastAt)}${_change(m.change)}',
                if (m.points.length > 1)
                  'Menor ${formatRate(m.minRate, unit)} · '
                      'mediana ${formatRate(m.medianRate, unit)}',
              ].join('\n'),
            ),
            trailing: Text(
              formatRate(m.lastRate, unit),
              style: text.titleSmall,
            ),
          ),
        const Divider(),
        Text('Compras', style: text.titleSmall),
        for (final p in points.reversed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${_dated(p.at)} · '
                    '${p.market.isEmpty ? 'Mercado não informado' : p.market}'
                    ' · ${formatQty(p.qty, unit)}',
                  ),
                ),
                const SizedBox(width: 8),
                Text(formatRate(p.rate, unit)),
              ],
            ),
          ),
      ],
    );
  }

  static String _change(double? change) {
    if (change == null) return '';
    final percent = (change * 100).round();
    if (percent == 0) return ', mesmo preço da vez anterior';
    return ', ${percent.abs()}% mais ${percent > 0 ? 'caro' : 'barato'} que '
        'na vez anterior';
  }
}

String _displayUnit(String unit) => switch (unit.trim().toLowerCase()) {
  'g' => 'kg',
  'ml' => 'L',
  _ => unit,
};

class _PriceChart extends StatelessWidget {
  const _PriceChart(this.product);
  final ProductPrices product;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final points = product.points;
    final first = points.first.at, last = points.last.at;
    // Real time distances, so a two-month gap looks like one.
    double x(PricePoint p) => p.at.difference(first).inMinutes.toDouble();
    final maxRate = points.map((p) => p.rate).reduce((a, b) => a > b ? a : b);
    final span = x(points.last);

    Widget label(String s) => Text(s, style: theme.textTheme.bodySmall);
    return Column(
      children: [
        Expanded(
          child: LineChart(
            LineChartData(
              minX: span == 0 ? -1 : 0,
              maxX: span == 0 ? 1 : span,
              minY: 0,
              maxY: maxRate * 1.2,
              gridData: FlGridData(
                drawVerticalLine: false,
                horizontalInterval: maxRate / 2,
                getDrawingHorizontalLine: (_) =>
                    FlLine(color: scheme.outlineVariant, strokeWidth: 1),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                bottomTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 76,
                    interval: maxRate / 2,
                    maxIncluded: false,
                    getTitlesWidget: (v, _) =>
                        label(formatRate(v, product.unit).split('/').first),
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => scheme.inverseSurface,
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipItems: (spots) => [
                    for (final s in spots)
                      LineTooltipItem(
                        '${formatRate(s.y, product.unit)}\n'
                        '${points[s.spotIndex].market}\n'
                        '${_dayFormat.format(points[s.spotIndex].at)}',
                        theme.textTheme.bodySmall!.copyWith(
                          color: scheme.onInverseSurface,
                        ),
                      ),
                  ],
                ),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: [for (final p in points) FlSpot(x(p), p.rate)],
                  color: scheme.primary,
                  barWidth: 2,
                  dotData: FlDotData(
                    getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                      radius: 4,
                      color: scheme.primary,
                      strokeWidth: 2,
                      strokeColor: scheme.surface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 76, top: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              label(_dayFormat.format(first)),
              label(_dayFormat.format(last)),
            ],
          ),
        ),
      ],
    );
  }
}

class _Sites extends ConsumerWidget {
  const _Sites();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final markets = ref.watch(_marketSitesProvider).value ?? const [];
    Widget tile((String, String) site) => ListTile(
      title: Text(site.$1),
      subtitle: const Text('abre o site'),
      trailing: const Icon(Icons.open_in_new),
      onTap: () => _open(context, site.$2),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
          child: Text(
            'Consultar preços fora do app',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final s in _officialSites) tile(s),
        ExpansionTile(
          title: const Text('Sites dos mercados de Curitiba'),
          children: [for (final s in markets) tile(s)],
        ),
      ],
    );
  }

  static Future<void> _open(BuildContext context, String url) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // Reported below, like any other refusal to open.
    }
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Não foi possível abrir o site.')),
      );
    }
  }
}
