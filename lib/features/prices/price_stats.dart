/// Price comparisons built only from what the house actually paid.
/// Pure Dart: no Flutter, no I/O, nothing estimated.
library;

import '../../core/format.dart';
import '../../core/models.dart';

/// Older prices are left out of market comparisons (still shown in history).
const priceMaxAge = Duration(days: 90);

/// What one purchase paid for one product (repeated lines are summed).
class PricePoint {
  const PricePoint({
    required this.purchaseId,
    required this.market,
    required this.at,
    required this.totalCents,
    required this.qty,
  });

  final String purchaseId;

  /// As typed. Empty when the market was not informed.
  final String market;
  final DateTime at;
  final int totalCents;
  final double qty;

  /// Not rounded: R$ 10,00 for 300 g is 3.33 cents/g, and rounding that to 3
  /// would distort every comparison. Only final amounts become integer cents.
  double get rate => totalCents / qty;

  String get marketKey => normalizeName(market);
}

class MarketPrice {
  /// [points] must be non-empty and oldest first.
  MarketPrice._(this.points);

  final List<PricePoint> points;

  PricePoint get last => points.last;
  String get market => last.market;
  double get lastRate => last.rate;
  DateTime get lastAt => last.at;

  double get minRate =>
      points.map((p) => p.rate).reduce((a, b) => a < b ? a : b);

  double get medianRate {
    final r = [for (final p in points) p.rate]..sort();
    final mid = r.length ~/ 2;
    return r.length.isOdd ? r[mid] : (r[mid - 1] + r[mid]) / 2;
  }

  /// Last price versus the previous one here: 0.1 = 10% more expensive.
  /// Null with a single price.
  double? get change =>
      points.length < 2 ? null : lastRate / points[points.length - 2].rate - 1;
}

/// History of one product in one unit. The same product bought in "kg" and in
/// "un" gives two histories, because those prices are not comparable.
class ProductPrices {
  ProductPrices._(this.key, this.name, this.unit, this.points);

  final String key, name, unit;

  /// Oldest first, all markets.
  final List<PricePoint> points;

  /// Cheapest latest price first. Purchases without a market are left out.
  late final List<MarketPrice> markets = () {
    final by = <String, List<PricePoint>>{};
    for (final p in points) {
      if (p.marketKey.isNotEmpty) (by[p.marketKey] ??= []).add(p);
    }
    return [for (final l in by.values) MarketPrice._(l)]
      ..sort((a, b) => a.lastRate.compareTo(b.lastRate));
  }();
}

/// One market's cost for the items it has prices for.
class MarketQuote {
  const MarketQuote({
    required this.market,
    required this.covered,
    required this.costCents,
    required this.oldest,
    required this.newest,
  });

  final String market;

  /// How many list items have a recent price in this market.
  final int covered;

  /// In [ListComparison.ranked], cost of the common items only. In
  /// [ListComparison.others], cost of the covered items (NOT comparable).
  final int costCents;

  /// Dates of the prices behind [costCents].
  final DateTime oldest, newest;
}

class ListComparison {
  const ListComparison({
    required this.totalItems,
    required this.commonItems,
    required this.ranked,
    required this.others,
  });

  final int totalItems;

  /// Names of the items priced in every ranked market.
  final List<String> commonItems;

  /// Cheapest first, all over exactly [commonItems]. Empty when no two markets
  /// share an item.
  final List<MarketQuote> ranked;

  /// Markets with prices that could not be fairly ranked.
  final List<MarketQuote> others;

  bool get isEmpty => ranked.isEmpty && others.isEmpty;

  /// Null without a ranking or when the first two cost the same.
  MarketQuote? get best =>
      ranked.length < 2 || ranked[0].costCents == ranked[1].costCents
      ? null
      : ranked.first;

  /// Less than a third of the list compared: too little for a recommendation.
  bool get isWeak => commonItems.length * 3 < totalItems;
}

class PriceStats {
  PriceStats._(this._products, this._idByName);

  factory PriceStats(List<Purchase> purchases) {
    // A name bought both linked and not linked to the pantry is the same
    // product, unless that name points to more than one pantry item.
    final ids = <String, Set<String>>{};
    for (final p in purchases) {
      for (final i in p.items) {
        final id = i.pantryItemId;
        if (id != null) (ids[normalizeName(i.name)] ??= {}).add(id);
      }
    }
    final idByName = {
      for (final e in ids.entries)
        if (e.value.length == 1) e.key: e.value.first,
    };

    final sorted = [...purchases]..sort((a, b) => a.at.compareTo(b.at));
    final products = <String, ProductPrices>{};
    for (final p in sorted) {
      final lines = <String, (PurchaseItem, int, double)>{};
      for (final i in p.items) {
        final cents = i.totalCents;
        // Zero or negative lines are gifts or discounts, not prices.
        if (cents == null || cents <= 0 || i.qty <= 0) continue;
        final k = _key(i.pantryItemId, i.name, i.unit, idByName);
        final old = lines[k];
        lines[k] = (i, cents + (old?.$2 ?? 0), i.qty + (old?.$3 ?? 0));
      }
      lines.forEach((k, l) {
        final point = PricePoint(
          purchaseId: p.id,
          market: p.market.trim(),
          at: p.at,
          totalCents: l.$2,
          qty: l.$3,
        );
        // Rebuilt so the display name follows the latest purchase.
        products[k] = ProductPrices._(k, l.$1.name, l.$1.unit, [
          ...?products[k]?.points,
          point,
        ]);
      });
    }
    return PriceStats._(products, idByName);
  }

  final Map<String, ProductPrices> _products;
  final Map<String, String> _idByName;

  static String _key(
    String? id,
    String name,
    String unit,
    Map<String, String> idByName,
  ) {
    final n = normalizeName(name);
    final product = id ?? idByName[n];
    return '${product != null ? 'id:$product' : 'n:$n'}'
        '|${unit.trim().toLowerCase()}';
  }

  /// Alphabetical.
  late final List<ProductPrices> products = _products.values.toList()
    ..sort((a, b) => normalizeName(a.name).compareTo(normalizeName(b.name)));

  List<ProductPrices> search(String text) {
    final words = normalizeName(text).split(' ');
    return [
      for (final p in products)
        if (words.every(normalizeName(p.name).contains)) p,
    ];
  }

  /// Falls back to the name when the item was only linked to the pantry after
  /// the purchases were made.
  ProductPrices? forItem(ListItem item) =>
      _products[_key(item.pantryItemId, item.name, item.unit, _idByName)] ??
      _products[_key(null, item.name, item.unit, const {})];

  /// Where this list costs less, using each market's latest price. Items with
  /// no price are reported through the coverage, never guessed.
  ListComparison compare(List<ListItem> list, {DateTime? now}) {
    final limit = (now ?? DateTime.now()).subtract(priceMaxAge);
    final items = [
      for (final i in list)
        if (i.qty > 0) i,
    ];

    // market key -> item index -> latest price there.
    final prices = <String, Map<int, PricePoint>>{};
    for (var n = 0; n < items.length; n++) {
      for (final m in forItem(items[n])?.markets ?? const <MarketPrice>[]) {
        if (m.lastAt.isBefore(limit)) continue;
        (prices[m.last.marketKey] ??= {})[n] = m.last;
      }
    }

    final (group, common) = _fairGroup(prices);

    MarketQuote quote(String market, Iterable<int> indexes) {
      final own = prices[market]!;
      final used = [for (final n in indexes) own[n]!]
        ..sort((a, b) => a.at.compareTo(b.at));
      return MarketQuote(
        market: used.last.market,
        covered: own.length,
        costCents: indexes.fold(
          0,
          (sum, n) => sum + (own[n]!.rate * items[n].qty).round(),
        ),
        oldest: used.first.at,
        newest: used.last.at,
      );
    }

    return ListComparison(
      totalItems: items.length,
      commonItems: [for (final n in common) items[n].name],
      ranked: [for (final m in group) quote(m, common)]
        ..sort((a, b) => a.costCents.compareTo(b.costCents)),
      others: [
        for (final m in prices.keys)
          if (!group.contains(m)) quote(m, prices[m]!.keys),
      ]..sort((a, b) => b.covered.compareTo(a.covered)),
    );
  }

  /// Starts from the two markets sharing the most items and adds others while
  /// the shared set stays at least half that size, so one market with few
  /// prices cannot reduce the whole comparison to almost nothing.
  static (Set<String>, List<int>) _fairGroup(
    Map<String, Map<int, PricePoint>> prices,
  ) {
    final keys = prices.keys.toList();
    var group = <String>{};
    var common = <int>{};
    for (var a = 0; a < keys.length; a++) {
      for (var b = a + 1; b < keys.length; b++) {
        final shared = prices[keys[a]]!.keys.toSet().intersection(
          prices[keys[b]]!.keys.toSet(),
        );
        if (shared.length > common.length) {
          common = shared;
          group = {keys[a], keys[b]};
        }
      }
    }
    if (group.isEmpty) return (group, const []);
    final minimum = (common.length / 2).ceil();
    while (true) {
      String? next;
      var nextCommon = <int>{};
      for (final k in keys) {
        if (group.contains(k)) continue;
        final shared = common.intersection(prices[k]!.keys.toSet());
        if (shared.length >= minimum && shared.length > nextCommon.length) {
          next = k;
          nextCommon = shared;
        }
      }
      if (next == null) break;
      group.add(next);
      common = nextCommon;
    }
    return (group, common.toList()..sort());
  }
}

/// "R$ 35,90/kg". Grams and millilitres are shown per kg and per L, because a
/// price per gram is unreadable.
String formatRate(double rate, String unit) {
  final (factor, label) = switch (unit.trim().toLowerCase()) {
    'g' => (1000, 'kg'),
    'ml' => (1000, 'L'),
    _ => (1, unit),
  };
  return '${formatCents((rate * factor).round())}/$label';
}
