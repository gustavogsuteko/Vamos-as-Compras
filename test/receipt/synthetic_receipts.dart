/// CUPONS SINTÉTICOS. Mercados, CNPJs, chaves, produtos e valores inventados
/// para teste. Não são notas reais e não representam a taxa de acerto do OCR.
library;

import 'dart:math' as math;

import 'package:vamos_as_compras/features/receipt/access_key.dart';
import 'package:vamos_as_compras/features/receipt/receipt_rows.dart';

/// Made-up CNPJ (root 00.000.000 with valid check digits only for the maths).
const fakeCnpj = '00000000000191';
const fakeCnpjText = '00.000.000/0001-91';

String syntheticKey({int number = 123, String yymm = '2612'}) {
  final body = '41$yymm${fakeCnpj}65001${'$number'.padLeft(9, '0')}1'
      '00000042';
  return '$body${accessKeyCheckDigit(body)}';
}

String spacedKey(String k) =>
    [for (var i = 0; i < 44; i += 4) k.substring(i, i + 4)].join(' ');

/// One item per row. '|' marks the columns that the OCR splits apart.
final oneRowReceipt = '''
MERCADO SINTETICO DE TESTE LTDA
CNPJ: $fakeCnpjText
RUA INVENTADA, 100 - CURITIBA - PR
Documento Auxiliar da Nota Fiscal de Consumidor Eletronica
CODIGO DESCRICAO|QTDE UN|VL UNIT|VL TOTAL
001 7890000000017 ARROZ BR TIPO1 5KG|2 UN X|25,90|51,80
002 7890000000024 LTE INTEG TIROL 1L|12 UN X|4,99|59,88
003 2000000000039 BANANA CATURRA|0,456 KG X|5,99|2,73
004 7890000000048 CAFE PO TRAD 500G|1 UN X|18,49|18,49
QTD. TOTAL DE ITENS|4
VALOR TOTAL R\$|132,90
DESCONTO R\$|2,90
VALOR A PAGAR R\$|130,00
FORMA DE PAGAMENTO|VALOR PAGO R\$
Dinheiro|150,00
Troco R\$|20,00
Informacao dos Tributos Totais Incidentes R\$|15,32
Consulte pela Chave de Acesso em
${spacedKey(syntheticKey())}
CONSUMIDOR NAO IDENTIFICADO
NFC-e n 123 Serie 1 Emissao 26/12/2026 10:32:15
''';

/// Two rows per item, with item discount and approximate taxes.
final twoRowReceipt = '''
SUPERMERCADO FICTICIO
CNPJ $fakeCnpjText IE 0000000000
DANFE NFC-e
ITEM CODIGO DESCRICAO
QTD UN VL UNIT R\$|VL TOTAL R\$
001 7890000000017 FEIJ PTO KICALDO 1KG
3 UN X 7,49 (2,10)|22,47
002 0000000000101 QJO MUSS FAT
0,350KG X 49,90 F1|17,47
DESCONTO|-1,50
003 7890000000055 DET YPE NEUTRO 500ML
4UNX2,39|9,56
QTDE. TOTAL DE ITENS 3
VALOR TOTAL R\$|49,50
DESCONTOS R\$|1,50
VALOR A PAGAR R\$|48,00
CARTAO DE DEBITO|48,00
EMISSAO: 05/12/2026 18:01:09
''';

List<String> rowsOf(String receipt) => [
      for (final l in receipt.trim().split('\n')) l.replaceAll('|', ' '),
    ];

/// Lays the receipt out like a photo: columns become separate fragments,
/// rotated by [tilt] radians, in an order that has nothing to do with reading.
List<OcrFragment> photoOf(
  String receipt, {
  double tilt = 0,
  bool informAngle = false,
  int seed = 7,
  double jitter = 0,
}) {
  final random = math.Random(seed);
  const rowHeight = 40.0, height = 28.0, charWidth = 13.0;
  final out = <OcrFragment>[];
  final lines = receipt.trim().split('\n');
  for (var i = 0; i < lines.length; i++) {
    final cols = lines[i].split('|');
    // First column at the left, the others aligned to the right margin.
    var right = 1050.0;
    final boxes = <(String, double, double)>[];
    for (var c = cols.length - 1; c > 0; c--) {
      final w = cols[c].length * charWidth;
      boxes.add((cols[c], right - w, right));
      right -= math.max(w + 20, 130);
    }
    final w = math.min(cols[0].length * charWidth, right - 20);
    boxes.add((cols[0], 20, 20 + w));
    for (final (text, l, r) in boxes) {
      final x = (l + r) / 2;
      final y = i * rowHeight + 30 + (random.nextDouble() - .5) * jitter;
      final cx = x * math.cos(tilt) - y * math.sin(tilt);
      final cy = x * math.sin(tilt) + y * math.cos(tilt);
      out.add(OcrFragment.oriented(
        text,
        cx: cx,
        cy: cy,
        width: r - l,
        height: height,
        angle: informAngle ? tilt : null,
      ));
    }
  }
  return out..shuffle(random);
}
