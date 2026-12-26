import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/features/receipt/receipt_matcher.dart';

PantryItem p(String name) => PantryItem(id: 'p-$name', name: name);
ListItem l(String name, {String? pantry}) => ListItem(
    id: 'l-$name', name: name, pantryItemId: pantry, createdAt: DateTime(2026));

void main() {
  // The app's own catalogue as a crowded pantry: the hard case.
  final names = [
    for (final e in jsonDecode(
        File('assets/data/catalogo.json').readAsStringSync()) as List)
      (e as Map)['nome'] as String,
  ];
  final crowded =
      ReceiptMatcher(pantry: [for (final n in names) p(n)], list: const []);

  const expected = {
    'LTE INTEG TIROL 1L': 'Leite',
    'LTE COND MOCA 395G': 'Leite condensado',
    'CREME LTE NESTLE 200G': 'Creme de leite',
    'ARROZ BR TIPO1 5KG': 'Arroz',
    'ARROZ INTEG URBANO 1KG': 'Arroz integral',
    'FEIJ PTO KICALDO 1KG': 'Feijão preto',
    'FEIJAO CARIOCA CALDO BOM 1KG': 'Feijão carioca',
    'QJO MUSS FAT': 'Queijo mussarela',
    'PRES COZ SADIA FAT': 'Presunto',
    'DET YPE NEUTRO 500ML': 'Detergente',
    'SAB PO OMO 1,6KG': 'Sabão em pó',
    'PAP HIG NEVE 12UN': 'Papel higiênico',
    'AG SANIT QBOA 2L': 'Água sanitária',
    'CR DENT COLGATE 90G': 'Creme dental',
    'OL SOJA SOYA 900ML': 'Óleo de soja',
    'ACUC REFIN UNIAO 1KG': 'Açúcar',
    'MACAR ESPAG RENATA 500G': 'Macarrão espaguete',
    'EXTR TOM ELEFANTE 340G': 'Extrato de tomate',
    'BANANA CATURRA': 'Banana',
    'TOMATE ITALIANO KG': 'Tomate',
    'PEITO FGO SADIA KG': 'Peito de frango',
    'AMAC DOWNY 1L': 'Amaciante',
  };
  expected.forEach((receipt, name) {
    test('$receipt → $name', () {
      final best = crowded.best(receipt);
      expect(best?.name, name,
          reason: [
            for (final c in crowded.rank(receipt).take(3))
              '${c.name} ${c.score.toStringAsFixed(2)}'
          ].join(', '));
    });
  });

  test('sem produto parecido fica sem vínculo', () {
    final m = ReceiptMatcher(pantry: [p('Leite'), p('Arroz')], list: const []);
    for (final d in [
      'PILHA DURACELL AA',
      'CREME LEITE NESTLE 200G',
      'LTE COND MOCA 395G',
      'LTE COCO SOCOCO 200ML',
      'LTE PO NINHO 400G',
      '',
      '7890',
    ]) {
      expect(m.best(d), isNull, reason: d);
    }
  });

  test('empate deixa o usuário escolher', () {
    final m = ReceiptMatcher(
        pantry: [p('Leite Tirol'), p('Leite Batavo')], list: const []);
    expect(m.best('LEITE 1L'), isNull);
    expect(m.rank('LEITE 1L'), hasLength(2));
  });

  test('prefere a variante certa', () {
    final m = ReceiptMatcher(
        pantry: [p('Leite desnatado'), p('Leite integral')], list: const []);
    expect(m.best('LTE INTEG TIROL 1L')?.name, 'Leite integral');
  });

  test('item da lista ligado à despensa sai como um só', () {
    final m = ReceiptMatcher(
      pantry: [p('Leite')],
      list: [l('Leite integral', pantry: 'p-Leite')],
    );
    final b = m.best('LTE INTEG TIROL 1L')!;
    expect(b.pantryItemId, 'p-Leite');
    expect(b.listItemId, 'l-Leite integral');
  });

  test('item digitado na lista e igual ao da despensa une os dois', () {
    final m = ReceiptMatcher(pantry: [p('Café')], list: [l('café')]);
    final b = m.best('CAFE MELITTA 500G')!;
    expect(b.pantryItemId, 'p-Café');
    expect(b.listItemId, 'l-café');
  });

  test('item só da lista não ganha vínculo com a despensa', () {
    final m = ReceiptMatcher(pantry: const [], list: [l('Vela')]);
    final b = m.best('VELA BRANCA')!;
    expect(b.pantryItemId, isNull);
    expect(b.listItemId, 'l-Vela');
  });

  test('aprende com o vínculo confirmado em cupom anterior', () {
    Purchase bought(String name, String id) => Purchase(
          id: 'c',
          market: '',
          at: DateTime(2026),
          items: [
            PurchaseItem(name: name, qty: 1, unit: 'un', pantryItemId: id)
          ],
          totalCents: 1,
          source: PurchaseSource.receipt,
          byName: '',
        );
    final m = ReceiptMatcher(
      pantry: [p('Achocolatado')],
      list: const [],
      history: [
        bought('NESCAU 2.0 400G', 'p-Achocolatado'),
        bought('TODDY', 'apagado'),
      ],
    );
    expect(m.best('nescau 2.0 400g')?.score, 1);
    expect(m.best('TODDY'), isNull);
  });

  test('nome legível expande só o que conhece', () {
    expect(readableName('LTE INTEG TIROL 1L'), 'Leite integral tirol 1l');
    expect(readableName(''), '');
  });
}
