/// Consumption forecast and shopping suggestions. Pure Dart: no I/O, no clock.
///
/// When is there enough history to forecast an item? Both must hold, within the
/// last [historyWindowDays] days:
///  * withdrawals on at least [minWithdrawalDays] different days; and
///  * at least [minObservedDays] days since the first thing recorded.
/// Below that no average and no end date are produced ([Consumption.perDay] is
/// null) and suggestions rely only on `minQty`/`targetQty`, saying so.
///
/// Only withdrawals are consumption. Adjustments (recounts) and purchases are
/// not. An undo is a movement of the SAME type with the opposite delta, so an
/// undone withdrawal leaves no trace in the average.
library;

import 'dart:math' as math;

import 'format.dart';
import 'models.dart';

const historyWindowDays = 90;
const minWithdrawalDays = 3;
const minObservedDays = 14;

/// "Running out": the stock is forecast to end within this many days.
const soonDays = 7;

/// Days a shopping trip must cover while the real cadence is unknown.
const defaultCycleDays = 30;

/// Trips with fewer lines (bread, milk) say nothing about the main shopping.
const minItemsForMainShopping = 5;

const _eps = 1e-6;

bool allowsFraction(String unit) =>
    const {'kg', 'l'}.contains(unit.toLowerCase());

/// What one tap on "Retirar" (or on a stepper) moves.
double quickStep(String unit) =>
    const {'g', 'ml'}.contains(unit.toLowerCase()) ? 100 : 1;

/// Whole units go up to the next integer; kg and L to the next tenth.
double roundUpForUnit(double qty, String unit) => allowsFraction(unit)
    ? (qty * 10 - _eps).ceilToDouble() / 10
    : (qty - _eps).ceilToDouble();

/// Removes the noise that adding 0.1 many times leaves behind.
double cleanQty(double qty) => (qty * 1000).roundToDouble() / 1000;

class Consumption {
  const Consumption({
    required this.withdrawalDays,
    required this.observedDays,
    this.perDay,
    this.daysLeft,
  });

  static const none = Consumption(withdrawalDays: 0, observedDays: 0);

  final int withdrawalDays;
  final int observedDays;

  /// Average per day; null while there is not enough history.
  final double? perDay;

  /// Days until the current stock ends; null when [perDay] is null.
  final double? daysLeft;

  bool get hasForecast => perDay != null;
  bool get endsSoon => daysLeft != null && daysLeft! <= soonDays;
}

class PurchaseSuggestion {
  const PurchaseSuggestion({
    required this.item,
    required this.qty,
    required this.reason,
    required this.consumption,
  });

  final PantryItem item;

  /// How much to ADD to the list, already net of what is there.
  final double qty;

  /// Ready to show, in Portuguese.
  final String reason;
  final Consumption consumption;
}

/// Ids of withdrawals and adjustments cancelled by a later opposite movement,
/// plus the ids of the movements that cancelled them.
Set<String> undoneMovementIds(Iterable<Movement> movements) {
  final open = <(String, MovementType, int), List<String>>{};
  final result = <String>{};
  for (final m in _oldestFirst(movements)) {
    if (m.type == MovementType.purchase) continue;
    final milli = (m.delta * 1000).round();
    final opposite = open[(m.pantryItemId, m.type, -milli)];
    // A withdrawal is always negative: a positive one can only be an undo, and
    // a negative one never undoes anything.
    final mayUndo = m.type == MovementType.adjustment || m.delta > 0;
    if (mayUndo && opposite != null && opposite.isNotEmpty) {
      result
        ..add(opposite.removeLast())
        ..add(m.id);
    } else {
      open.putIfAbsent((m.pantryItemId, m.type, milli), () => []).add(m.id);
    }
  }
  return result;
}

List<Movement> _oldestFirst(Iterable<Movement> movements) {
  final indexed = movements.indexed.toList();
  // Repositories deliver newest first, so the index breaks ties in reverse.
  indexed.sort((a, b) {
    final c = a.$2.at.compareTo(b.$2.at);
    return c != 0 ? c : b.$1.compareTo(a.$1);
  });
  return [for (final m in indexed) m.$2];
}

/// Consumption of every pantry item, keyed by item id.
Map<String, Consumption> consumptionByItem({
  required List<PantryItem> pantry,
  required List<Movement> movements,
  required DateTime now,
}) {
  final undone = undoneMovementIds(movements);
  final byItem = <String, List<Movement>>{};
  for (final m in _oldestFirst(movements)) {
    if (undone.contains(m.id)) continue;
    byItem.putIfAbsent(m.pantryItemId, () => []).add(m);
  }
  return {
    for (final item in pantry)
      item.id: _consumption(item, byItem[item.id] ?? const [], now),
  };
}

Consumption _consumption(
  PantryItem item,
  List<Movement> history,
  DateTime now,
) {
  if (history.isEmpty) return Consumption.none;
  final windowStart = now.subtract(const Duration(days: historyWindowDays));
  final startsInWindow = !history.first.at.isBefore(windowStart);
  final start = startsInWindow ? history.first.at : windowStart;

  var used = 0.0;
  final days = <(int, int, int)>{};
  for (final m in history) {
    if (m.type != MovementType.withdrawal || m.at.isBefore(start)) continue;
    used -= m.delta;
    if (m.delta < 0) days.add((m.at.year, m.at.month, m.at.day));
  }
  // When the record opens with a withdrawal, that unit starts being used at
  // that moment: counting it would have n units over n-1 intervals.
  final first = history.first;
  if (startsInWindow && first.type == MovementType.withdrawal) {
    used += first.delta;
  }

  final observed = now.difference(start).inMinutes / Duration.minutesPerDay;
  final enough =
      days.length >= minWithdrawalDays &&
      observed >= minObservedDays &&
      used > _eps;
  final perDay = enough ? used / observed : null;
  return Consumption(
    withdrawalDays: days.length,
    observedDays: math.max(0, observed.floor()),
    perDay: perDay,
    daysLeft: perDay == null ? null : math.max(0.0, item.qty) / perDay,
  );
}

/// Cadence of the main shopping trips: days covered by one trip and days until
/// the next one (null while there are fewer than 3 main trips).
({int cycleDays, int? daysToNext}) shoppingCycle(
  List<Purchase> purchases,
  DateTime now,
) {
  final days = {
    for (final p in purchases)
      if (p.items.length >= minItemsForMainShopping)
        DateTime.utc(p.at.year, p.at.month, p.at.day),
  }.toList()..sort();
  if (days.length < 3) return (cycleDays: defaultCycleDays, daysToNext: null);
  final gaps = [
    for (var i = 1; i < days.length; i++)
      days[i].difference(days[i - 1]).inDays,
  ]..sort();
  final mid = gaps.length ~/ 2;
  final median = gaps.length.isOdd
      ? gaps[mid]
      : ((gaps[mid - 1] + gaps[mid]) / 2).round();
  final cycle = median.clamp(7, 45);
  final today = DateTime.utc(now.year, now.month, now.day);
  return (
    cycleDays: cycle,
    daysToNext: cycle - today.difference(days.last).inDays,
  );
}

/// What to add to the list, most urgent first.
///
/// An item enters when its stock is at or below the minimum, or when the
/// forecast says it ends soon: within [soonDays], or before the following trip
/// if the main shopping is due. The quantity restores `targetQty`, or covers a
/// whole shopping cycle when consumption asks for more. Items with minimum and
/// target zero are the ones nobody wants replaced, and never enter.
List<PurchaseSuggestion> suggestPurchases({
  required List<PantryItem> pantry,
  required List<Movement> movements,
  required List<Purchase> purchases,
  required List<ListItem> list,
  required DateTime now,
}) {
  final consumption = consumptionByItem(
    pantry: pantry,
    movements: movements,
    now: now,
  );
  final cycle = shoppingCycle(purchases, now);
  final shoppingIsDue = cycle.daysToNext != null && cycle.daysToNext! <= 5;
  final horizon = shoppingIsDue ? cycle.cycleDays : soonDays;

  final result = <PurchaseSuggestion>[];
  for (final item in pantry) {
    if (item.minQty <= 0 && item.targetQty <= 0) continue;
    final use = consumption[item.id]!;
    final stock = math.max(0.0, item.qty);
    final endsInTime = use.daysLeft != null && use.daysLeft! <= horizon;
    if (!item.isLow && !endsInTime) continue;

    final onList = list.where((l) => isSameProduct(l, item)).toList();
    // Different units cannot be subtracted: someone already took care of it.
    if (onList.any((l) => l.unit != item.unit)) continue;
    final listed = onList.fold(0.0, (sum, l) => sum + l.qty);

    final forCycle = (use.perDay ?? 0) * cycle.cycleDays;
    var goal = math.max(item.targetQty, forCycle);
    // Low although the target is met (e.g. minimum equal to target): one more.
    if (goal <= stock + _eps) goal = stock + quickStep(item.unit);
    final need = goal - stock - listed;
    if (need <= _eps) continue;

    result.add(
      PurchaseSuggestion(
        item: item,
        qty: cleanQty(roundUpForUnit(need, item.unit)),
        reason: _reason(item, stock, use, listed),
        consumption: use,
      ),
    );
  }
  double urgency(PurchaseSuggestion s) =>
      s.item.qty <= 0 ? -1 : s.consumption.daysLeft ?? soonDays.toDouble();
  result.sort((a, b) {
    final c = urgency(a).compareTo(urgency(b));
    return c != 0
        ? c
        : normalizeName(a.item.name).compareTo(normalizeName(b.item.name));
  });
  return result;
}

/// Linked by id or, for lines typed by hand, by name.
bool isSameProduct(ListItem line, PantryItem item) => line.pantryItemId != null
    ? line.pantryItemId == item.id
    : normalizeName(line.name) == normalizeName(item.name);

String _reason(PantryItem item, double stock, Consumption use, double listed) {
  final parts = <String>[
    stock <= 0
        ? (item.qty < 0 ? 'Acabou (confira a contagem)' : 'Acabou')
        : 'Resta ${formatQty(stock, item.unit)}'
              '${item.isLow ? ', mínimo ${formatQty(item.minQty)}' : ''}',
    if (use.hasForecast) ...[
      if (stock > 0) describeDaysLeft(use.daysLeft!),
      'Média: ${describeRate(use.perDay!, item.unit)}',
    ] else if (use.withdrawalDays == 0)
      'Sem histórico de uso: quantidade pela meta de '
          '${formatQty(item.targetQty, item.unit)}'
    else
      'Pouco histórico de uso: quantidade pela meta de '
          '${formatQty(item.targetQty, item.unit)}',
    if (listed > 0) 'Já há ${formatQty(listed, item.unit)} na lista',
  ];
  return '${parts.join('. ')}.';
}

String describeDaysLeft(double days) {
  final d = days.floor();
  if (d <= 0) return 'Deve acabar hoje';
  return 'Deve durar cerca de $d ${d == 1 ? 'dia' : 'dias'}';
}

/// Per month when the daily figure would be too small to read.
String describeRate(double perDay, String unit) {
  final daily = perDay >= 1;
  final value = ((daily ? perDay : perDay * 30) * 10).round() / 10;
  return '${formatQty(value, unit)} por ${daily ? 'dia' : 'mês'}';
}
