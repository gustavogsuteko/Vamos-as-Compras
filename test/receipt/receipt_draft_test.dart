import 'dart:math';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/features/receipt/receipt_draft.dart';
import 'package:vamos_as_compras/features/receipt/receipt_ocr_mlkit.dart';
import 'package:vamos_as_compras/features/receipt/receipt_parser.dart';

import 'synthetic_receipts.dart';

void main() {
  const cheese = PantryItem(
      id: 'q', name: 'Queijo mussarela', unit: 'g', category: 'frios');

  DraftItem draft(String name, double qty, int total, {String unit = 'un'}) =>
      DraftItem(
          id: 0, name: name, qty: qty, unit: unit, totalCents: total);

  ReceiptSave save(List<DraftItem> items, {bool stock = true, String? key}) {
    var n = 0;
    return buildReceiptSave(
      fallbackId: 'reserva',
      accessKey: key,
      market: ' Mercado ',
      at: DateTime(2026, 12, 26),
      totalCents: 1000,
      byName: 'Teste',
      items: items,
      addToPantry: stock,
      pantry: const [cheese],
      list: [
        ListItem(
            id: 'l1',
            name: 'Vela',
            category: 'limpeza',
            createdAt: DateTime(2026)),
      ],
      newId: () => 'novo${n++}',
    );
  }

  test('id é a chave quando existe', () {
    final key = syntheticKey();
    expect(save([], key: key).purchase.id, key);
    expect(save([], key: key).purchase.receiptKey, key);
    expect(save([]).purchase.id, 'reserva');
  });

  test('converte kg para g quando a despensa conta em g', () {
    final s = save([
      draft('QJO MUSS', .35, 1747, unit: 'kg')
        ..link = PantryLink.existing
        ..pantryItemId = 'q',
    ]);
    final i = s.purchase.items.single;
    expect((i.qty, i.unit, i.pantryItemId, i.category), (350, 'g', 'q', 'frios'));
    expect(i.totalCents, 1747);
  });

  test('duas linhas do mesmo produto novo criam um item só, com estoque 0', () {
    final s = save([
      for (var i = 0; i < 2; i++)
        draft('CAFE X', 1, 900)
          ..link = PantryLink.create
          ..newPantryName = i == 0 ? 'Café' : ' cafe ',
    ]);
    expect(s.newPantryItems.single.name, 'Café');
    expect(s.newPantryItems.single.qty, 0);
    expect(s.purchase.items.map((i) => i.pantryItemId).toSet(), {'novo0'});
    expect(s.stockProducts, 1);
  });

  test('sem somar na despensa nada é vinculado nem criado', () {
    final s = save(stock: false, [
      draft('QJO MUSS', 350, 1747, unit: 'g')
        ..link = PantryLink.existing
        ..pantryItemId = 'q',
      draft('VELA', 1, 200)
        ..link = PantryLink.create
        ..listItemId = 'l1',
      draft('OUTRO', 1, 200)..listItemId = 'apagado',
    ]);
    expect(s.purchase.items.every((i) => i.pantryItemId == null), isTrue);
    expect(s.newPantryItems, isEmpty);
    expect(s.listItemIds, ['l1']);
  });

  test('desconto do item entra no valor pago; total ausente fica nulo', () {
    final s = save([
      draft('A', 1, 1000)..discountCents = 150,
      DraftItem(id: 1, name: 'B', qty: 1),
    ]);
    expect(s.purchase.items.map((i) => i.totalCents), [850, null]);
  });

  test('valores digitados', () {
    expect(parseTypedCents('12,90'), 1290);
    expect(parseTypedCents('12.9'), 1290);
    expect(parseTypedCents('12'), 1200);
    expect(parseTypedCents('R\$ 1.234,56'), 123456);
    expect(parseTypedCents('1.234'), 123400);
    expect(parseTypedCents('12,999'), isNull);
    expect(parseTypedCents('-5'), isNull);
    expect(parseTypedCents(''), isNull);
    expect(parseTypedMoneyE4('3,999'), 39990);
    for (final v in [0, 5, 1290, 123456]) {
      expect(parseTypedCents(centsToText(v)), v);
      expect(parseTypedMoneyE4(e4ToText(v)), v);
    }
  });

  test('unidades incompatíveis', () {
    expect(unitsConflict('un', 'pct'), isFalse);
    expect(unitsConflict('kg', 'g'), isFalse);
    expect(unitsConflict('un', 'kg'), isTrue);
    expect(unitsConflict('un', 'dz'), isTrue);
  });

  test('linha do ML Kit vira fragmento seguindo a inclinação', () {
    final f = fragmentFromLine(TextLine(
      text: 'ARROZ',
      elements: const [],
      boundingBox: const Rect.fromLTRB(0, 0, 100, 120),
      recognizedLanguages: const [],
      cornerPoints: const [
        Point(20, 0), Point(20, 100), Point(0, 100), Point(0, 0), //
      ],
      confidence: null,
      angle: null,
    ));
    expect(f.width, 100);
    expect(f.height, 20);
    expect(f.angle, closeTo(pi / 2, 1e-9));
  });

  test('aceitar tira as dúvidas, mas não inventa quantidade', () {
    final d = DraftItem(id: 0, name: 'A', issues: {
      ItemIssue.missingQty,
      ItemIssue.missingTotal,
    });
    expect(d.canAccept, isFalse);
    d.qty = 1;
    d.recheck();
    expect(d.issues, {ItemIssue.missingTotal});
    d.accept();
    expect(d.issues, isEmpty);
    expect(d.totalCents, isNull);
  });
}
