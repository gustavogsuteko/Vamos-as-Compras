import 'package:flutter_test/flutter_test.dart';
import 'package:vamos_as_compras/core/format.dart';
import 'package:vamos_as_compras/features/list/quick_add_parser.dart';

/// name | qty | unit | package
String show(String text) => [
  for (final e in parseQuickAdd(text))
    [
      e.name,
      e.qty % 1 == 0 ? e.qty.toInt() : e.qty,
      e.unit ?? '-',
      e.packSize == null
          ? '-'
          : '${e.packSize! % 1 == 0 ? e.packSize!.toInt() : e.packSize}${e.packUnit}',
    ].join('|'),
].join('; ');

void main() {
  const cases = {
    'leite': 'leite|1|-|-',
    '2 leite, café 500g, pão': 'leite|2|-|-; café|1|-|500g; pão|1|-|-',
    '2 leite, café 500g': 'leite|2|-|-; café|1|-|500g',
    '1,5 kg carne': 'carne|1.5|kg|-',
    '1,5 kg carne moída': 'carne moída|1.5|kg|-',
    '1.5kg de carne moída': 'carne moída|1.5|kg|-',
    'arroz 5kg x2': 'arroz|2|-|5kg',
    '2 arroz 5kg': 'arroz|2|-|5kg',
    '2x leite': 'leite|2|-|-',
    '2 x leite': 'leite|2|-|-',
    'leite 2x': 'leite|2|-|-',
    'leite 2': 'leite|2|-|-',
    'meia dúzia de ovos': 'ovos|6|un|-',
    'dúzia de ovos': 'ovos|12|un|-',
    '2 dúzias de ovos': 'ovos|24|un|-',
    'ovos 1 dúzia': 'ovos|12|un|-',
    'dois leites': 'leites|2|-|-',
    'meio quilo de queijo': 'queijo|0.5|kg|-',
    '1/2 kg queijo': 'queijo|0.5|kg|-',
    '2 pacotes de café': 'café|2|pct|-',
    'café 2 pacotes': 'café|2|pct|-',
    '3 caixas de leite 1L': 'leite|3|cx|1L',
    'refrigerante 1,5 L': 'refrigerante|1|-|1.5L',
    'pão 7 grãos': 'pão 7 grãos|1|-|-',
    'sal e pimenta': 'sal e pimenta|1|-|-',
    'leite,, 2 leite': 'leite|3|-|-',
    'leites; 2 Leite': 'leites|3|-|-',
    'leite\n2 pão\n\n': 'leite|1|-|-; pão|2|-|-',
    'leite,3 pão': 'leite|1|-|-; pão|3|-|-',
    '7up': '7up|1|-|-',
    '3 em 1 lava-louças': '3 em 1 lava-louças|1|-|-',
    'cachaça 51': 'cachaça 51|1|-|-',
    '2 kg': '2 kg|1|-|-',
    '1.000 g farinha': 'farinha|1000|g|-',
    '1.500,5 g farinha': 'farinha|1500.5|g|-',
    'água 1.500 ml': 'água|1|-|1500ml',
    '0.456 kg queijo': 'queijo|0.456|kg|-',
    '12': '12|1|-|-',
    '0 leite': '0 leite|1|-|-',
    'x2': 'x2|1|-|-',
    '  ,; \n ': '',
  };
  for (final c in cases.entries) {
    test(
      '"${c.key.replaceAll('\n', r'\n')}"',
      () => expect(show(c.key), c.value),
    );
  }

  test('never drops or crashes on odd input', () {
    for (final s in [
      '½ kg queijo',
      '...',
      '🍌 2',
      '1/2',
      '9999999999 a',
      '-1 leite',
      '2 ,',
    ]) {
      expect(parseQuickAdd(s), hasLength(1), reason: s);
    }
  });

  test('nameKey ignores accents, case, plural and spacing of measures', () {
    expect(nameKey('Pães'), nameKey('pao'));
    expect(nameKey('Limões'), nameKey('limão'));
    expect(nameKey('OVOS'), nameKey('ovo'));
    expect(nameKey('Café 500 g'), nameKey('cafe 500g'));
    expect(nameKey('leite'), isNot(nameKey('leite de coco')));
  });

  test('parseQty reads numbers the Brazilian way', () {
    expect(
      {
        for (final t in [
          '1.000', '12.345.678', '1.5', '1,5', '0.456', '0,456', //
          '1.234,5', '1.0000', '1000', '1.23',
        ])
          t: parseQty(t),
      },
      {
        '1.000': 1000, '12.345.678': 12345678, '1.5': 1.5, '1,5': 1.5, //
        '0.456': .456, '0,456': .456, '1.234,5': 1234.5, '1.0000': 1,
        '1000': 1000, '1.23': 1.23,
      },
    );
    expect(parseQty('a'), isNull);
    expect(parseQty('-1'), isNull);
  });

  test('packOf reads the package from a list name', () {
    expect(packOf('Arroz 5 kg'), (5.0, 'kg'));
    expect(packOf('Pão 7 grãos'), isNull);
  });
}
