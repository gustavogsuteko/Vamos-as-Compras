import 'package:flutter_test/flutter_test.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/features/prices/price_stats.dart';

final now = DateTime(2026, 12, 26);
var _id = 0;

Purchase buy(String market, int daysAgo, List<PurchaseItem> items) => Purchase(
  id: 'p${_id++}',
  market: market,
  at: now.subtract(Duration(days: daysAgo)),
  items: items,
  totalCents: 0,
  source: PurchaseSource.list,
  byName: 'Ana',
);

PurchaseItem paid(
  String name,
  int? cents, {
  double qty = 1,
  String unit = 'un',
  String? id,
}) => PurchaseItem(
  name: name,
  qty: qty,
  unit: unit,
  totalCents: cents,
  pantryItemId: id,
);

ListItem want(String name, {double qty = 1, String unit = 'un', String? id}) =>
    ListItem(
      id: name,
      name: name,
      qty: qty,
      unit: unit,
      pantryItemId: id,
      createdAt: now,
    );

void main() {
  group('histórico por produto', () {
    test('último, menor, mediana, data e variação por mercado', () {
      final s = PriceStats([
        buy('Condor', 1, [paid('Arroz', 3000)]), // out of order on purpose
        buy('Condor', 60, [paid('Arroz', 2000)]),
        buy('Condor', 30, [paid('Arroz', 2500)]),
        buy('Festval', 10, [paid('Arroz', 2800)]),
      ]);
      final markets = s.products.single.markets;
      expect(markets.map((m) => m.market), ['Festval', 'Condor']);
      final c = markets.last;
      expect(c.lastRate, 3000);
      expect(c.minRate, 2000);
      expect(c.medianRate, 2500);
      expect(c.lastAt, now.subtract(const Duration(days: 1)));
      expect(c.change, closeTo(0.2, 1e-9));
      expect(markets.first.change, isNull);
    });

    test('mediana com quantidade par de preços', () {
      final s = PriceStats([
        buy('A', 2, [paid('Sal', 200)]),
        buy('A', 1, [paid('Sal', 301)]),
      ]);
      expect(s.products.single.markets.single.medianRate, 250.5);
    });

    test('ignora sem preço, zero, desconto e quantidade zero', () {
      final s = PriceStats([
        buy('A', 1, [
          paid('X', null),
          paid('X', 0),
          paid('X', -100),
          paid('X', 500, qty: 0),
        ]),
      ]);
      expect(s.products, isEmpty);
    });

    test('unidades diferentes não se misturam', () {
      final s = PriceStats([
        buy('A', 2, [paid('Tomate', 900, unit: 'kg')]),
        buy('A', 1, [paid('Tomate', 100)]),
        buy('A', 1, [paid('Tomate', 950, unit: 'KG')]),
      ]);
      expect(s.products, hasLength(2));
      expect(s.forItem(want('tomate', unit: 'kg'))!.points, hasLength(2));
    });

    test('soma linhas repetidas da mesma compra', () {
      final s = PriceStats([
        buy('A', 1, [paid('Leite', 500), paid('Leite', 1300, qty: 2)]),
      ]);
      expect(s.products.single.points.single.rate, 600);
    });

    test('preço por grama não perde precisão', () {
      final s = PriceStats([
        buy('A', 1, [paid('Queijo', 1000, qty: 300, unit: 'g')]),
      ]);
      final r = s.products.single.points.single.rate;
      expect(formatRate(r, 'g'), contains('33,33/kg'));
    });

    test('junta por item da despensa e por nome, sem acento', () {
      final s = PriceStats([
        buy('A', 3, [paid('LEITE INT TIROL', 500, id: 'leite')]),
        buy('A', 2, [paid('Pão', 100)]),
        buy('A', 1, [paid('pao', 120)]),
      ]);
      expect(s.products, hasLength(2));
      expect(s.forItem(want('Leite', id: 'leite')), isNotNull);
      expect(s.forItem(want('leite int tirol')), isNotNull);
      expect(s.forItem(want('PÃO'))!.points, hasLength(2));
      expect(s.search('tirol leite'), hasLength(1));
    });

    test('nome ligado a dois itens da despensa não é adivinhado', () {
      final s = PriceStats([
        buy('A', 2, [paid('Leite', 500, id: 'a')]),
        buy('A', 1, [paid('Leite', 700, id: 'b')]),
      ]);
      expect(s.products, hasLength(2));
      expect(s.forItem(want('Leite')), isNull);
    });

    test('item ligado à despensa depois das compras ainda acha o preço', () {
      final s = PriceStats([
        buy('A', 1, [paid('Arroz', 2000)]),
      ]);
      expect(s.forItem(want('Arroz', id: 'novo')), isNotNull);
    });

    test('mercado sem nome fica no histórico, fora da comparação', () {
      final p = PriceStats([
        buy(' ', 1, [paid('Sal', 200)]),
      ]).products.single;
      expect(p.points, hasLength(1));
      expect(p.markets, isEmpty);
    });
  });

  group('onde sai mais barato', () {
    test('ranqueia só os itens em comum e mostra a cobertura', () {
      final s = PriceStats([
        buy('Condor', 5, [paid('Arroz', 2000), paid('Café', 1500)]),
        // Cheaper bill only because it has no coffee price.
        buy('Festval', 9, [paid('Arroz', 2200)]),
      ]);
      final c = s.compare([
        want('Arroz', qty: 2),
        want('Café'),
        want('Sal'),
      ], now: now);
      expect(c.totalItems, 3);
      expect(c.commonItems, ['Arroz']);
      expect(c.ranked.map((q) => (q.market, q.costCents, q.covered)), [
        ('Condor', 4000, 2),
        ('Festval', 4400, 1),
      ]);
      expect(c.best!.market, 'Condor');
      expect(c.best!.oldest, now.subtract(const Duration(days: 5)));
    });

    test('mercado com poucos preços não encolhe a comparação', () {
      final all = [for (var i = 0; i < 6; i++) 'P$i'];
      final s = PriceStats([
        buy('A', 1, [for (final n in all) paid(n, 100)]),
        buy('B', 1, [for (final n in all) paid(n, 90)]),
        buy('C', 1, [paid('P0', 10)]),
      ]);
      final c = s.compare([for (final n in all) want(n)], now: now);
      expect(c.commonItems, hasLength(6));
      expect(c.best!.market, 'B');
      expect(c.others.single.market, 'C');
      expect(c.isWeak, isFalse);
    });

    test('sem item em comum não há ranking', () {
      final s = PriceStats([
        buy('A', 1, [paid('X', 100)]),
        buy('B', 1, [paid('Y', 100)]),
      ]);
      final c = s.compare([want('X'), want('Y')], now: now);
      expect(c.ranked, isEmpty);
      expect(c.best, isNull);
      expect(c.others, hasLength(2));
    });

    test('empate não elege vencedor', () {
      final s = PriceStats([
        buy('A', 1, [paid('X', 100)]),
        buy('B', 1, [paid('X', 100)]),
      ]);
      expect(s.compare([want('X')], now: now).best, isNull);
    });

    test('preço com mais de 90 dias não entra', () {
      final s = PriceStats([
        buy('A', 91, [paid('X', 100)]),
        buy('B', 1, [paid('X', 200)]),
      ]);
      final c = s.compare([want('X')], now: now);
      expect(c.ranked, isEmpty);
      expect(c.others.single.market, 'B');
    });

    test('mesmo mercado com grafia diferente é um só', () {
      final s = PriceStats([
        buy('Atacadão', 9, [paid('X', 100)]),
        buy('atacadao ', 1, [paid('X', 150)]),
      ]);
      expect(s.products.single.markets.single.points, hasLength(2));
    });

    test('pouca cobertura é marcada como fraca; lista vazia não quebra', () {
      final s = PriceStats([
        buy('A', 1, [paid('X', 100)]),
        buy('B', 1, [paid('X', 200)]),
      ]);
      expect(
        s.compare([
          want('X'),
          for (var i = 0; i < 9; i++) want('N$i'),
        ], now: now).isWeak,
        isTrue,
      );
      expect(s.compare([], now: now).isEmpty, isTrue);
    });
  });
}
