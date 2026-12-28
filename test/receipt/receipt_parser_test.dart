import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:vamos_as_compras/features/receipt/access_key.dart';
import 'package:vamos_as_compras/features/receipt/receipt_parser.dart';

import 'synthetic_receipts.dart';

ParsedReceipt parseText(String text) => parseReceiptRows([
      for (final r in rowsOf(text)) ReceiptRow(r),
    ]);

/// Wraps item rows with a minimal header and total.
ParsedItem single(String rows) =>
    parseText('CODIGO DESCRICAO QTDE UN VL UNIT VL TOTAL\n$rows').items.single;

void expectOneRowReceipt(ParsedReceipt r) {
  expect([for (final i in r.items) i.description], [
    'ARROZ BR TIPO1 5KG',
    'LTE INTEG TIROL 1L',
    'BANANA CATURRA',
    'CAFE PO TRAD 500G',
  ]);
  expect([for (final i in r.items) i.qty], [2, 12, 0.456, 1]);
  expect([for (final i in r.items) i.unit], ['un', 'un', 'kg', 'un']);
  expect([for (final i in r.items) i.totalCents], [5180, 5988, 273, 1849]);
  expect(r.items.every((i) => !i.needsReview), isTrue);
  expect(r.totalCents, 13000);
  expect(r.discountCents, 290);
  expect(r.differenceCents, 0);
}

void main() {
  group('linhas visuais', () {
    test('fragmentos fora de ordem e colunas separadas', () {
      expect(buildRows(photoOf(oneRowReceipt)), rowsOf(oneRowReceipt));
    });

    for (final degrees in [-4, -2, -1, 1, 2, 3, 5]) {
      test('inclinação de $degrees graus, sem ângulo informado', () {
        final tilt = degrees * math.pi / 180;
        expect(buildRows(photoOf(oneRowReceipt, tilt: tilt, jitter: 5)),
            rowsOf(oneRowReceipt));
      });
    }

    for (final degrees in [-12, 8, 20, 90]) {
      test('inclinação de $degrees graus, com ângulo do OCR', () {
        final tilt = degrees * math.pi / 180;
        expect(
          buildRows(photoOf(oneRowReceipt,
              tilt: tilt, informAngle: true, jitter: 5)),
          rowsOf(oneRowReceipt),
        );
      });
    }

    test('sem texto', () => expect(buildRows(const []), isEmpty));
  });

  group('cupom inteiro', () {
    test('um item por linha, a partir da foto embaralhada', () {
      final r = parseReceipt([photoOf(oneRowReceipt, tilt: .03, jitter: 4)]);
      expectOneRowReceipt(r);
      expect(r.market, 'MERCADO SINTETICO DE TESTE LTDA');
      expect(r.cnpj, fakeCnpj);
      expect(r.date, DateTime(2026, 12, 26, 10, 32, 15));
      expect(r.accessKey, syntheticKey());
      expect(r.paidCents, 15000);
      expect(r.changeCents, 2000);
      expect(r.items.first.code, '7890000000017');
      expect(r.items.first.sequence, 1);
      expect(r.warnings, isEmpty);
      expect(r.unreadRows, isEmpty);
    });

    test('dois por linha, com desconto no item', () {
      final r = parseReceipt([photoOf(twoRowReceipt)]);
      expect([for (final i in r.items) i.description], [
        'FEIJ PTO KICALDO 1KG',
        'QJO MUSS FAT',
        'DET YPE NEUTRO 500ML',
      ]);
      expect([for (final i in r.items) i.qty], [3, 0.35, 4]);
      expect([for (final i in r.items) i.totalCents], [2247, 1747, 956]);
      expect(r.items[1].discountCents, 150);
      expect(r.discountCents, 150, reason: 'não conta o desconto duas vezes');
      expect(r.totalCents, 4800);
      expect(r.differenceCents, 0);
      expect(r.market, 'SUPERMERCADO FICTICIO');
      expect(r.date, DateTime(2026, 12, 5, 18, 1, 9));
      expect(r.warnings, isEmpty);
    });

    test('soma diferente do total avisa e mostra a diferença', () {
      final r = parseText(oneRowReceipt.replaceAll('130,00', '135,00'));
      expect(r.differenceCents, -500);
      expect(r.warnings.join(), contains('soma dos itens não bate'));
    });

    test('total já líquido não desconta outra vez', () {
      final r = parseText('''
001 7890000000017 ARROZ 1 UN X 30,00 30,00
DESCONTO -5,00
TOTAL R\$ 25,00
PIX 25,00''');
      expect(r.totalCents, 2500);
      expect(r.differenceCents, 0);
    });

    test('total não lido fica nulo', () {
      final r = parseText('''
001 7890000000017 ARROZ 1 UN X 30,00 30,00
TOTAL R\$ 3O.O''');
      expect(r.totalCents, isNull);
      expect(r.differenceCents, isNull);
      expect(r.warnings.join(), contains('total do cupom não foi lido'));
    });

    test('CPF/CNPJ do consumidor não vira CNPJ do mercado', () {
      final r = parseText('''
MERCADO SINTETICO
CODIGO DESCRICAO QTDE UN VL UNIT VL TOTAL
001 7890000000017 ARROZ 1 UN X 30,00 30,00
TOTAL R\$ 30,00
CONSUMIDOR CNPJ $fakeCnpjText''');
      expect(r.cnpj, isNull);
    });

    test('contagem e sequência denunciam item perdido', () {
      final r = parseText('''
CODIGO DESCRICAO QTDE UN VL UNIT VL TOTAL
001 7890000000017 ARROZ 1 UN X 30,00 30,00
003 7890000000024 LEITE 1 UN X 5,00 5,00
QTD TOTAL DE ITENS 3
TOTAL R\$ 41,00''');
      expect(r.warnings.join(' '), contains('faltar o item 2'));
      expect(r.warnings.join(' '), contains('diz 3 itens e foram lidos 2'));
    });

    test('foto sem cupom não inventa nada', () {
      final r = parseText('BOLO DE CENOURA\nBATA TUDO NO LIQUIDIFICADOR');
      expect(r.items, isEmpty);
      expect(r.totalCents, isNull);
      expect(parseReceipt(const []).items, isEmpty);
    });
  });

  group('erros comuns de OCR', () {
    void ok(String row, double qty, int total, {String unit = 'un'}) {
      test(row, () {
        final i = single('001 7890000000017 PRODUTO SINTETICO $row');
        expect(i.description, 'PRODUTO SINTETICO');
        expect(i.qty, qty);
        expect(i.unit, unit);
        expect(i.totalCents, total);
        expect(i.issues, isEmpty);
      });
    }

    ok('2 UN x 5,90 11,80', 2, 1180);
    ok('2 UN × 5,90 11,80', 2, 1180);
    ok('2UNX5,90 11,80', 2, 1180);
    ok('2 un X 5,90 11,80', 2, 1180);
    ok('2 UN X 5.90 11.80', 2, 1180);
    ok('l UN X 5,9O 5,9O', 1, 590);
    ok('I UN X S,90 5,90', 1, 590);
    ok('2 UN X 5 ,90 11, 80', 2, 1180);
    ok('2,0000 UN X 5,9000 11,80', 2, 1180);
    ok('2 UN 5,90 11,80', 2, 1180);
    ok('2 UN X 5,90 (1,23) 11,80 F1', 2, 1180);
    ok('2 UN X R\$ 5,90 T18,00% 11,80', 2, 1180);
    ok('O,456 KG X 39,90 18,19', .456, 1819, unit: 'kg');
    ok('0.456KG X 39.90 18.19', .456, 1819, unit: 'kg');
    ok('0,456 K6 X 39,90 18,19', .456, 1819, unit: 'kg');
    ok('1,234 KG X 1.234,56 1.523,45', 1.234, 152345, unit: 'kg');

    test('número na descrição não vira quantidade', () {
      final i = single('001 7890000000017 OVOS BRANCOS 12 UN 1 UN X 10,90 10,90');
      expect(i.description, 'OVOS BRANCOS 12 UN');
      expect(i.qty, 1);
    });

    test('truncamento de um centavo é aceito', () {
      expect(single('PAO FRANCES 0,333 KG X 15,99 5,32').issues, isEmpty);
    });

    test('qtd × unitário ≠ total fica para conferir', () {
      final i = single('001 7890000000017 ARROZ 2 UN X 25,90 57,80');
      expect(i.issues, {ItemIssue.mathMismatch});
      expect(i.totalCents, 5780, reason: 'mantém o que foi lido');
    });

    test('correção de dígito que não fecha a conta é apontada', () {
      expect(
        single('001 7890000000017 ARROZ 2 UN X 25,9O 57,80').issues,
        containsAll([ItemIssue.mathMismatch, ItemIssue.uncertainDigits]),
      );
    });

    test('total ausente não é calculado', () {
      final i = single('001 7890000000017 ARROZ 2 UN X 25,90');
      expect(i.qty, 2);
      expect(i.unitPriceE4, 259000);
      expect(i.totalCents, isNull);
      expect(i.issues, contains(ItemIssue.missingTotal));
    });

    test('vírgula perdida não é adivinhada', () {
      final i = single('001 7890000000017 ARROZ 2 UN X 25,90 5180');
      expect(i.totalCents, isNull);
      expect(i.needsReview, isTrue);
    });

    test('quantidade ilegível fica nula', () {
      final i = single('001 7890000000017 ARROZ ? UN X 25,90 25,90');
      expect(i.qty, isNull);
      expect(i.issues, contains(ItemIssue.missingQty));
      expect(i.totalCents, 2590);
    });

    test('item sem linha de quantidade continua visível', () {
      final r = parseText('''
CODIGO DESCRICAO QTDE UN VL UNIT VL TOTAL
001 7890000000017 ARROZ
002 7890000000024 LEITE
2 UN X 5,00 10,00
TOTAL R\$ 40,00''');
      expect(r.items, hasLength(2));
      expect(r.items.first.description, 'ARROZ');
      expect(r.items.first.totalCents, isNull);
      expect(r.items.last.totalCents, 1000);
    });

    test('descrição quebrada em duas linhas', () {
      final r = parseText('''
CODIGO DESCRICAO QTDE UN VL UNIT VL TOTAL
001 7890000000017 BISCOITO RECHEADO
CHOCOLATE 1 UN X 3,00 3,00
TOTAL R\$ 3,00''');
      expect(r.items.single.description, 'BISCOITO RECHEADO CHOCOLATE');
    });

    test('palavras do rodapé com zero no lugar do O', () {
      final r = parseText('''
001 7890000000017 ARROZ 1 UN X 30,00 30,00
VAL0R T0TAL R\$ 30,00
CART0 DE CREDITO
DINHEIR0 30,00''');
      expect(r.totalCents, 3000);
      expect(r.paidCents, 3000);
    });

    test('total em linha separada do rótulo', () {
      final r = parseText('''
001 7890000000017 ARROZ 1 UN X 30,00 30,00
VALOR A PAGAR R\$
30,00''');
      expect(r.totalCents, 3000);
    });

    test('item cancelado gera aviso', () {
      final r = parseText('''
001 7890000000017 ARROZ 1 UN X 30,00 30,00
ITEM CANCELADO 001 -30,00
TOTAL R\$ 0,00''');
      expect(r.warnings.join(), contains('cancelado'));
    });

    test('produto com DESC no nome não é desconto', () {
      final r = parseText('''
CODIGO DESCRICAO QTDE UN VL UNIT VL TOTAL
001 7890000000017 DESCASCADOR LEGUMES
1 UN X 9,90 9,90
002 7890000000024 DESINFETANTE PINHO 1 UN X 5,00 5,00
TOTAL R\$ 14,90''');
      expect(r.items, hasLength(2));
      expect(r.discountCents, 0);
      expect(r.differenceCents, 0);
    });

    test('unidade não impressa só vale se a conta fechar', () {
      expect(single('001 7890000000017 ARROZ 2 25,90 51,80').qty, 2);
      expect(single('001 7890000000017 ARROZ 2 25,90 51,90').qty, isNull);
    });
  });

  group('várias fotos', () {
    List<String> slice(String receipt, int from, int to) =>
        rowsOf(receipt).sublist(from, to);
    ParsedReceipt join(List<List<String>> pages) {
      final m = mergePages(pages);
      return parseReceiptRows(m.rows, extraWarnings: m.warnings);
    }

    final n = rowsOf(oneRowReceipt).length;

    test('sobreposição com número do item é unida', () {
      final r = join([slice(oneRowReceipt, 0, 7), slice(oneRowReceipt, 6, n)]);
      expectOneRowReceipt(r);
      expect(r.warnings.single, contains('contadas uma vez'));
    });

    test('linha cortada na borda usa a leitura completa', () {
      final a = slice(oneRowReceipt, 0, 8);
      a[7] = '003 2000000000039 BANANA CA';
      expectOneRowReceipt(join([a, slice(oneRowReceipt, 5, n)]));
    });

    test('fotos embaralhadas e inclinadas em sentidos opostos', () {
      final all = oneRowReceipt.trim().split('\n');
      final r = parseReceipt([
        photoOf(all.sublist(0, 9).join('\n'), tilt: .03),
        photoOf(all.sublist(6).join('\n'), tilt: -.03, seed: 3),
      ]);
      expectOneRowReceipt(r);
    });

    test('sem emenda clara mantém tudo e avisa', () {
      final r = join([slice(oneRowReceipt, 0, 7), slice(oneRowReceipt, 7, n)]);
      expectOneRowReceipt(r);
      expect(r.warnings.single, contains('emenda'));
    });

    test('itens iguais e legítimos na emenda não são apagados', () {
      final r = join([
        [
          'CODIGO DESCRICAO QTDE UN VL UNIT VL TOTAL',
          'LEITE SINTETICO 1 UN X 5,00 5,00',
          'LEITE SINTETICO 1 UN X 5,00 5,00',
        ],
        [
          'LEITE SINTETICO 1 UN X 5,00 5,00',
          'TOTAL R\$ 15,00',
        ],
      ]);
      expect(r.items, hasLength(3));
      expect(r.items.last.issues, {ItemIssue.possibleDuplicate});
      expect(r.differenceCents, 0);
      expect(r.warnings.single, contains('repetido'));
    });

    test('números de item diferentes nunca são unidos', () {
      final r = join([
        [
          'CODIGO DESCRICAO QTDE UN VL UNIT VL TOTAL',
          '001 7890000000017 LEITE 1 UN X 5,00 5,00',
        ],
        ['002 7890000000017 LEITE 1 UN X 5,00 5,00', 'TOTAL R\$ 10,00'],
      ]);
      expect(r.items, hasLength(2));
      expect(r.items.any((i) => i.needsReview), isFalse);
    });

    test('mesma foto duas vezes não duplica', () {
      final all = slice(oneRowReceipt, 0, n);
      expectOneRowReceipt(join([all, all]));
    });

    test('fotos fora de ordem avisam', () {
      final r = join([slice(oneRowReceipt, 8, n), slice(oneRowReceipt, 0, 8)]);
      expect(r.warnings.join(), contains('ordem das fotos'));
    });
  });

  group('chave de acesso', () {
    final key = syntheticKey();

    test('dígito verificador', () {
      expect(isValidAccessKey(key), isTrue);
      final other = (int.parse(key[43]) + 1) % 10;
      expect(isValidAccessKey('${key.substring(0, 43)}$other'), isFalse);
      expect(isValidAccessKey(key.replaceRange(30, 31, '9')), isFalse);
      expect(isValidAccessKey('0' * 44), isFalse);
      expect(isValidAccessKey(key.substring(1)), isFalse);
    });

    test('chave em duas linhas e com O no lugar do zero', () {
      final text = spacedKey(key).replaceFirst('0000', 'O0O0');
      final r = parseText('CHAVE\n${text.substring(0, 30)}\n'
          '${text.substring(30)}');
      expect(r.accessKey, key);
    });

    test('chave com erro não é aceita', () {
      final bad = key.replaceRange(30, 31, key[30] == '9' ? '8' : '9');
      final r = parseText(spacedKey(bad));
      expect(r.accessKey, isNull);
      expect(r.warnings.join(), contains('Leia o QR Code'));
    });

    test('QR das versões 2 e 3', () {
      const base = 'https://www.fazenda.pr.gov.br/nfce/qrcode';
      expect(extractAccessKey('$base?p=$key|2|1|1|ABCDEF0123'), key);
      expect(extractAccessKey('$base?p=$key|3|1'), key);
      expect(extractAccessKey('$base?p=$key%7C3%7C1'), key);
      expect(extractAccessKey('$base?chNFe=$key&nVersao=100'), key);
      expect(extractAccessKey(spacedKey(key)), key);
      expect(extractAccessKey('https://exemplo.com/produto/123'), isNull);
    });

    test('só abre endereço do governo, sempre em https', () {
      expect(officialQueryUri('https://www.fazenda.pr.gov.br/nfce/q?p=1')
          .toString(), 'https://www.fazenda.pr.gov.br/nfce/q?p=1');
      expect(officialQueryUri('http://www.fazenda.pr.gov.br/nfce/q?p=1')
          ?.scheme, 'https');
      expect(officialQueryUri('https://www.sefaz.rs.gov.br/x'), isNotNull);
      for (final bad in [
        'https://pr.gov.br.golpe.com/x',
        'https://golpepr-gov.br/x',
        'https://golpegov.br/x',
        'https://www.fazenda.pr.gov.br@golpe.com/x',
        'https://golpe.com/?u=pr.gov.br',
        'https://www.fazenda.pr.gov.br:8443/x',
        'javascript:alert(1)',
        'intent://www.fazenda.pr.gov.br/x',
        'file:///pr.gov.br',
        key,
        '',
      ]) {
        expect(officialQueryUri(bad), isNull, reason: bad);
      }
    });
  });

  test('dinheiro exige os centavos', () {
    expect(parseMoneyCents('1.234,56'), 123456);
    expect(parseMoneyCents('12.90'), 1290);
    expect(parseMoneyCents('1290'), isNull);
    expect(parseMoneyCents('12,9'), isNull);
    expect(parseMoneyCents('abc'), isNull);
  });
}
