import 'package:flutter_test/flutter_test.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/features/list/units.dart';
import 'package:vamos_as_compras/features/receipt/receipt_draft.dart';
import 'package:vamos_as_compras/features/receipt/receipt_stock.dart';

void main() {
  StockEntry entry(String name, double qty, String unit, String pantryUnit) =>
      stockEntry(
          qty: qty,
          unit: unit,
          pantryUnit: pantryUnit,
          pack: receiptPackOf(name));

  group('embalagem na descrição', () {
    const cases = <String, (int, double?, String?)?>{
      'ARROZ TIO JOAO 5KG': (1, 5, 'kg'),
      'ARROZ 5 KG TIO JOAO': (1, 5, 'kg'),
      'OLEO SOJA 900ML': (1, 900, 'ml'),
      'CAFE PO TRAD 500G': (1, 500, 'g'),
      'LTE INTEG TIROL 1L': (1, 1, 'L'),
      'SAB PO OMO 1,6KG': (1, 1.6, 'kg'),
      'SAB PO OMO 1.6KG': (1, 1.6, 'kg'),
      'AGUA MIN 1.500ML': (1, 1500, 'ml'),
      'LEITE TIROL 12X1L': (12, 1, 'L'),
      'CERV LATA 12 X 350ML': (12, 350, 'ml'),
      'OVOS BRANCOS C/12': (12, null, null),
      'OVOS BRANCOS C/ 30': (30, null, null),
      'PAP HIG NEVE 12UN': (12, null, null),
      'PAP HIG NEVE 4X30M': (4, null, null),
      // Nothing, or more than one reading.
      'ARROZ TIPO 1': null,
      'TOMATE KG': null,
      'ALCOOL 46 INPM': null,
      'LEITE 1L C/12': null,
      'SAB LEVE 500G PAGUE 450G': null,
      'REFRI 7UP': null,
      'PILHA AA C/1': null,
      '': null,
    };
    cases.forEach((text, want) => test('"$text"', () {
          final p = receiptPackOf(text);
          expect(p == null ? null : (p.count, p.size, p.unit), want);
        }));
  });

  test('conta na unidade da despensa', () {
    final rice = entry('ARROZ TIO JOAO 5KG', 2, 'un', 'kg');
    expect((rice.qty, rice.math), (10, '2 × 5 kg = 10 kg'));
    expect(entry('OLEO 900ML', 2, 'un', 'L').qty, 1.8);
    expect(entry('CAFE 500G', 3, 'pct', 'kg').qty, 1.5);
    final milk = entry('LEITE 12X1L', 2, 'cx', 'L');
    expect((milk.qty, milk.math), (24, '2 × 12 × 1 L = 24 L'));
    expect(entry('OVOS C/30', 2, 'un', 'dz').qty, 5);
    expect(entry('QJO', .35, 'kg', 'g').math, '0,35 kg = 350 g');
    expect(entry('ARROZ 5KG', 2, 'un', 'un').math, isNull);
  });

  test('sem como saber, pergunta', () {
    for (final e in [
      entry('ARROZ', 2, 'un', 'kg'),
      entry('ARROZ 5KG', 2, 'un', 'L'),
      entry('BANANA', .9, 'kg', 'un'),
      entry('OVOS', 1, 'un', 'dz'),
      entry('LEITE 1L C/12', 1, 'un', 'L'),
    ]) {
      expect(e.qty, isNull);
      expect(e.needsAnswer, isTrue);
    }
    final eggs = entry('OVOS C/12', 1, 'un', 'un');
    expect((eggs.qty, eggs.packages, eggs.needsAnswer), (1, 12, true));
  });

  test('mesmo resultado do fechamento pela lista', () {
    for (final name in ['Arroz 5 kg', 'Café 500 g', 'Leite 1 L', 'Sal']) {
      for (final from in units) {
        for (final to in units) {
          // Dozens differ on purpose. On a receipt one "UN" of eggs is a
          // package, not an egg; and a dozen packages is not one package.
          if (from != to && (from == 'dz' || to == 'dz')) continue;
          final item = ListItem(
              id: '', name: name, qty: 2, unit: from, createdAt: DateTime(2026));
          expect(entry(name, 2, from, to).qty, stockQty(item, to),
              reason: '$name: $from → $to');
        }
      }
    }
  });

  test('renomear não perde o tamanho lido no cupom', () {
    final d = DraftItem(id: 0, name: 'ARROZ TIO JOAO 5KG', qty: 2)
      ..name = 'Arroz';
    expect(d.stockIn('kg').qty, 10);
  });

  test('quantidade digitada vale só para aquele vínculo', () {
    final d = DraftItem(id: 0, name: 'ARROZ', qty: 2)..setStock(9, 'kg');
    expect(d.stockIn('kg').qty, 9);
    expect(d.stockIn('un').qty, 2);
    d.applyMatch(null);
    expect(d.stockIn('kg').qty, isNull);
  });

  test('sem resposta, não grava 2 kg: salva sem mexer na despensa', () {
    final s = buildReceiptSave(
      fallbackId: 'n',
      accessKey: null,
      market: '',
      at: DateTime(2026),
      totalCents: 5000,
      byName: '',
      items: [
        DraftItem(id: 0, name: 'ARROZ', qty: 2, totalCents: 5000)
          ..link = PantryLink.existing
          ..pantryItemId = 'p'
          ..accept(),
      ],
      addToPantry: true,
      pantry: const [PantryItem(id: 'p', name: 'Arroz', unit: 'kg')],
      list: const [],
      newId: () => 'x',
    );
    final i = s.purchase.items.single;
    expect((i.qty, i.unit, i.pantryItemId, i.totalCents), (2, 'un', null, 5000));
  });
}
