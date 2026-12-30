/// Brands at home and on the shopping list. Pure Dart.
library;

import 'format.dart';
import 'models.dart';

/// "Tio João, Camil" is two brands.
List<String> brandsOf(String? text) => [
  for (final b in (text ?? '').split(','))
    if (b.trim().isNotEmpty) b.trim(),
];

/// Null when there is no brand at all.
String? joinBrands(Iterable<String> brands) {
  final seen = <String>{};
  final unique = [
    for (final b in brands)
      if (seen.add(normalizeName(b))) b,
  ];
  return unique.isEmpty ? null : unique.join(', ');
}

/// Brand at home after buying: what was left stays next to what arrived. An
/// unknown brand changes nothing.
String? brandAfterBuying({
  required String? atHome,
  required double qtyBefore,
  required String? bought,
}) => brandsOf(bought).isEmpty
    ? atHome
    : joinBrands([if (qtyBefore > 0) ...brandsOf(atHome), ...brandsOf(bought)]);

/// The brand a list line stands for. Null when there is none.
String? brandToBuy(ListItem line, PantryItem? pantry) =>
    joinBrands(brandsOf(line.brand ?? pantry?.preferredBrand));

/// "Tio João · em casa há Camil": what to pick and, when it is another one,
/// what it would be mixed with. Empty when there is nothing to say.
String brandNote(ListItem line, PantryItem? pantry) {
  final wanted = brandToBuy(line, pantry);
  final home = pantry == null || pantry.qty <= 0
      ? const <String>[]
      : brandsOf(pantry.brand);
  final same = {for (final b in brandsOf(wanted)) normalizeName(b)};
  final others = [
    for (final b in home)
      if (!same.contains(normalizeName(b))) b,
  ];
  return [
    ?wanted,
    if (others.isNotEmpty) 'em casa há ${others.join(' e ')}',
  ].join(' · ');
}

/// The first of [brands] written in [text], such as a receipt line.
String? brandIn(String text, Iterable<String> brands) {
  final words = normalizeName(text).split(' ').toSet();
  for (final b in brands) {
    final own = normalizeName(b).split(' ');
    if (own.first.isNotEmpty && own.every(words.contains)) return b;
  }
  return null;
}
