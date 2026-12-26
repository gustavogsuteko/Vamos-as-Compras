import 'package:flutter_test/flutter_test.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/features/receipt/receipt_draft.dart';
import 'package:vamos_as_compras/features/receipt/receipt_matcher.dart';
import 'package:vamos_as_compras/features/receipt/receipt_reconcile.dart';

PurchaseItem bought(String name,
        {double qty = 1, String unit = 'un', int? cents, String? id}) =>
    PurchaseItem(
        name: name, qty: qty, unit: unit, totalCents: cents, pantryItemId: id);

Purchase closed(String id, DateTime at,
        {String market = 'X',
        int total = 10000,
        List<PurchaseItem> items = const [],
        PurchaseSource source = PurchaseSource.list}) =>
    Purchase(
        id: id,
        market: market,
        at: at,
        items: items,
        totalCents: total,
        source: source,
        byName: '');

DraftItem line(String name, double qty, int? cents,
        {String unit = 'un', String? id, int? index}) =>
    DraftItem(id: 0, name: name, qty: qty, unit: unit, totalCents: cents)
      ..link = id == null ? PantryLink.none : PantryLink.existing
      ..pantryItemId = id
      ..boughtIndex = index;

void main() {
  final day = DateTime(2026, 12, 26, 22);

  test('candidatas: só lista, até um dia de distância, mais provável antes',
      () {
    final r = replaceableBy([
      closed('longe', day, total: 50000),
      closed('perto', DateTime(2026, 12, 25, 1), total: 10100, market: 'Sol'),
      closed('depois', DateTime(2026, 12, 27, 0, 30), total: 90000),
      closed('antiga', DateTime(2026, 12, 24, 23, 59)),
      closed('cupom', day, source: PurchaseSource.receipt),
    ], at: day, market: 'SUPERMERCADO SOL LTDA', totalCents: 10000);
    expect(r.map((p) => p.id), ['perto', 'longe', 'depois']);
  });

  test('mercados comparados sem palavras genéricas', () {
    expect(sameMarket('Condor', 'CONDOR SUPER CENTER LTDA'), isTrue);
    expect(sameMarket('Supermercado Sol', 'Supermercado Lua'), isFalse);
    expect(sameMarket('', ''), isFalse);
  });

  test('duas compras parecidas não vêm pré-selecionadas', () {
    final two = [closed('a', day, market: 'A'), closed('b', day, market: 'B')];
    expect(
        evidentReplacement(two, market: '', totalCents: 10000, items: const []),
        isNull);
  });

  test('duas compras parecidas: o mercado decide', () {
    final two = [
      closed('a', day, market: 'Mercado Sol'),
      closed('b', day, market: 'Mercado Lua'),
    ];
    expect(
        evidentReplacement(two,
            market: 'LUA ALIMENTOS SA', totalCents: 10000, items: const [])?.id,
        'b');
  });

  test('compara somando linhas do mesmo produto e convertendo unidade', () {
    final r = reconcile(
      closed('a', day, items: [
        bought('Leite', qty: 6, cents: 3000, id: 'leite'),
        bought('Leite', qty: 6, cents: 3000, id: 'leite'),
        bought('Queijo', qty: 350, unit: 'g', cents: 1747, id: 'queijo'),
        bought('Banana', qty: 1, unit: 'kg', id: 'banana'),
        bought('Vela', id: 'vela'),
      ]),
      [
        line('LTE', 12, 6000, id: 'leite'),
        line('QJO', .35, 1747, unit: 'kg', id: 'queijo'),
        line('BANANA', .9, 500, unit: 'kg', id: 'banana'),
        line('PAO', 1, 300),
      ],
    );
    expect(r.onlyMarked.map((i) => i.name), ['Vela']);
    expect(r.onlyOnReceipt.map((i) => i.name), ['PAO']);
    expect(r.different.single.marked.name, 'Banana');
    expect(r.different.single.receiptQty, .9);
  });

  test('unidades incomparáveis não viram diferença de quantidade', () {
    final r = reconcile(
      closed('a', day,
          items: [bought('Arroz', qty: 5, unit: 'kg', cents: 2590, id: 'z')]),
      [line('ARROZ 5KG', 1, 2590, id: 'z')],
    );
    expect(r.isEmpty, isTrue);
  });

  test('item sem despensa é ligado pela posição na compra', () {
    final r = reconcile(closed('a', day, items: [bought('Café')]),
        [line('CAFE', 1, 100, index: 0)]);
    expect(r.isEmpty, isTrue);
  });

  test('itens marcados ajudam no vínculo', () {
    const pantry = [
      PantryItem(id: 't', name: 'Leite Tirol'),
      PantryItem(id: 'b', name: 'Leite Batavo'),
      PantryItem(id: 'n', name: 'Pão integral'),
    ];
    MatchCandidate? best(String text, PurchaseItem item, {int? cents}) =>
        ReceiptMatcher(pantry: pantry, list: const [], bought: [item])
            .best(text, totalCents: cents);
    // The same price settles a partial name; another price does not.
    final batavo = bought('Leite Batavo', cents: 599, id: 'b');
    expect(best('LEITE 1L', batavo, cents: 599)?.pantryItemId, 'b');
    expect(best('LEITE 1L', batavo, cents: 700), isNull);
    expect(best('PILHA AA', batavo, cents: 599), isNull);
  });

  test('limite de produtos conta os dois lados da substituição', () {
    final original = closed('a', day, items: [bought('Vela', id: 'vela')]);
    final s = buildReceiptSave(
      fallbackId: 'novo',
      accessKey: null,
      market: 'X',
      at: day,
      totalCents: 100,
      byName: '',
      items: [line('LTE', 1, 100, id: 'l')],
      addToPantry: true,
      pantry: const [PantryItem(id: 'l', name: 'Leite')],
      list: const [],
      newId: () => 'x',
      replaces: original,
    );
    expect(s.stockProducts, 2);
    expect(s.purchase.replacesId, 'a');
  });
}
