import '../../core/models.dart';

/// Calendar month that can be compared and counted.
extension type const Month(int index) {
  Month.of(DateTime d) : index = d.year * 12 + d.month - 1;

  int get year => index ~/ 12;
  int get number => index % 12 + 1;

  static const _short = [
    'jan', 'fev', 'mar', 'abr', 'mai', 'jun', //
    'jul', 'ago', 'set', 'out', 'nov', 'dez',
  ];
  static const _long = [
    'Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', //
    'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro',
  ];
  String get short => _short[number - 1];
  String get long => '${_long[number - 1]} de $year';
}

/// The last [count] months, oldest first, including the current one.
List<Month> lastMonths(DateTime now, {int count = 6}) => [
  for (var i = count - 1; i >= 0; i--) Month(Month.of(now).index - i),
];

/// Newest month first.
Map<Month, List<Purchase>> purchasesByMonth(List<Purchase> purchases) {
  final result = <Month, List<Purchase>>{};
  for (final p in [...purchases]..sort((a, b) => b.at.compareTo(a.at))) {
    result.putIfAbsent(Month.of(p.at), () => []).add(p);
  }
  return result;
}

int totalOf(Iterable<Purchase> purchases) =>
    purchases.fold(0, (sum, p) => sum + p.totalCents);

typedef MonthFlow = ({Month month, double bought, double used});

/// Bought and taken out of the pantry, month by month. An undone withdrawal is
/// a positive one, so the sum already cancels it.
List<MonthFlow> flowByMonth(
  List<Movement> movements,
  String pantryItemId,
  List<Month> months,
) {
  final bought = <Month, double>{}, used = <Month, double>{};
  for (final m in movements) {
    if (m.pantryItemId != pantryItemId) continue;
    final month = Month.of(m.at);
    switch (m.type) {
      case MovementType.purchase:
        bought[month] = (bought[month] ?? 0) + m.delta;
      case MovementType.withdrawal:
        used[month] = (used[month] ?? 0) - m.delta;
      case MovementType.adjustment: // Corrections are not consumption.
    }
  }
  double clean(double? v) =>
      v == null || v <= 0 ? 0 : (v * 1000).round() / 1000;
  return [
    for (final m in months)
      (month: m, bought: clean(bought[m]), used: clean(used[m])),
  ];
}
