import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/catalog.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../data/providers.dart';
import 'quick_add_parser.dart';

/// A product the app knows: from the pantry, from past purchases or from the
/// built-in catalog.
class KnownProduct {
  KnownProduct({
    required this.name,
    required this.category,
    required this.unit,
    this.emoji,
    this.imageUrl,
    this.pantryItemId,
    this.fromHouse = false,
  }) : key = nameKey(name) {
    addKey(name);
  }

  final String name, unit, key;
  String category;
  String? emoji, imageUrl;
  final String? pantryItemId;

  /// Pantry or history (ranked above the catalog).
  bool fromHouse;
  bool _categoryLearned = false;

  /// How often, and when last, the house bought it.
  int count = 0;
  DateTime lastAt = DateTime(0);

  /// Every normalized way of writing it.
  final Set<String> keys = {};

  void addKey(String text) => keys
    ..add(normalizeName(text))
    ..add(nameKey(text));
}

/// Suggestions and automatic category/unit/link. All in memory, no network.
class ProductIndex {
  ProductIndex({
    List<PantryItem> pantry = const [],
    List<Purchase> purchases = const [],
    Catalog catalog = const Catalog([]),
  }) {
    void add(KnownProduct p) {
      products.add(p);
      _byKey.putIfAbsent(p.key, () => p);
    }

    for (final i in pantry) {
      add(
        KnownProduct(
          name: i.name,
          category: i.category,
          unit: i.unit,
          emoji: i.emoji,
          imageUrl: i.imageUrl,
          pantryItemId: i.id,
          fromHouse: true,
        ).._categoryLearned = i.category != 'outros',
      );
    }
    // "Arroz 5 kg" in the pantry is also found as "arroz".
    for (final p in products) {
      final base = parseEntry('1 ${p.name}');
      if (base?.packSize != null) _alias(p, base!.name);
    }
    for (final c in catalog.products) {
      var p = _byKey[nameKey(c.name)];
      if (p == null) {
        p = KnownProduct(
          name: c.name,
          category: c.category,
          unit: c.unit,
          emoji: c.emoji,
        );
        add(p);
      } else {
        p.emoji ??= c.emoji;
        if (p.category == 'outros') p.category = c.category;
      }
      for (final synonym in c.keys.skip(1)) {
        _alias(p, synonym);
      }
    }
    final byId = {
      for (final p in products)
        if (p.pantryItemId != null) p.pantryItemId!: p,
    };
    for (final purchase in purchases) {
      for (final line in purchase.items) {
        var p = byId[line.pantryItemId] ?? find(parseEntry('1 ${line.name}'));
        if (p == null) {
          if (line.name.trim().isEmpty) continue;
          p = KnownProduct(
            name: line.name,
            category: line.category,
            unit: line.unit,
          );
          add(p);
        }
        p.count++;
        p.fromHouse = true;
        if (purchase.at.isAfter(p.lastAt)) p.lastAt = purchase.at;
        // Newest purchase wins: correcting the aisle once teaches the house.
        if (!p._categoryLearned && line.category != 'outros') {
          p.category = line.category;
          p._categoryLearned = true;
        }
      }
    }
  }

  final List<KnownProduct> products = [];
  final Map<String, KnownProduct> _byKey = {};

  void _alias(KnownProduct p, String text) {
    // A synonym never takes the place of a product with that exact name.
    if (identical(_byKey.putIfAbsent(nameKey(text), () => p), p)) {
      p.addKey(text);
    }
  }

  KnownProduct? find(ParsedEntry? e) =>
      e == null ? null : _byKey[nameKey(e.label)] ?? _byKey[nameKey(e.name)];

  /// "café pilão" -> "café": good enough for aisle and emoji, never for links.
  KnownProduct? guess(String name) {
    final words = nameKey(name).split(' ');
    for (var n = words.length - 1; n > 0; n--) {
      final p = _byKey[words.take(n).join(' ')];
      if (p != null) return p;
    }
    return null;
  }

  static const _basics = [
    'Leite', 'Ovos', 'Arroz', 'Feijão preto', 'Café em pó', 'Pão francês', //
    'Banana', 'Tomate', 'Papel higiênico', 'Detergente',
  ];

  /// What the house usually buys, for the empty field.
  List<KnownProduct> frequent({int limit = 8, Set<String> except = const {}}) {
    final house = products.where((p) => p.fromHouse).toList()..sort(_byUse);
    return {
      ...house,
      for (final b in _basics) ?_byKey[nameKey(b)],
    }.where((p) => !except.contains(p.key)).take(limit).toList();
  }

  static int _byUse(KnownProduct a, KnownProduct b) {
    final c = b.count.compareTo(a.count);
    return c != 0 ? c : b.lastAt.compareTo(a.lastAt);
  }

  List<KnownProduct> search(String text, {int limit = 6}) {
    final q = normalizeName(text), singular = nameKey(text);
    if (q.isEmpty) return const [];
    final scored = <(int, KnownProduct)>[];
    for (final p in products) {
      var best = 99;
      for (final k in p.keys) {
        final s = k == q || k == singular
            ? 0
            : k.startsWith(q) || k.startsWith(singular)
            ? (p.fromHouse ? 1 : 3)
            : k.contains(' $q') || k.contains(' $singular')
            ? (p.fromHouse ? 2 : 4)
            : q.length >= 4 && _almost(q, k)
            ? 5
            : 99;
        if (s < best) best = s;
      }
      if (best < 99) scored.add((best, p));
    }
    scored.sort((a, b) {
      var c = a.$1.compareTo(b.$1);
      if (c == 0) c = _byUse(a.$2, b.$2);
      return c != 0 ? c : a.$2.name.length.compareTo(b.$2.name.length);
    });
    return [for (final s in scored.take(limit)) s.$2];
  }

  /// One typo between [q] and the beginning of [key].
  static bool _almost(String q, String key) {
    for (var n = q.length - 1; n <= q.length + 1; n++) {
      if (n > 0 && n <= key.length && _oneEdit(q, key.substring(0, n))) {
        return true;
      }
    }
    return false;
  }

  static bool _oneEdit(String a, String b) {
    if (a.length > b.length) return _oneEdit(b, a);
    var i = 0;
    while (i < a.length && a[i] == b[i]) {
      i++;
    }
    return a.length == b.length
        ? a.substring(i < a.length ? i + 1 : i) ==
              b.substring(i < b.length ? i + 1 : i)
        : a.substring(i) == b.substring(i + 1);
  }
}

final productIndexProvider = Provider<ProductIndex>(
  (ref) => ProductIndex(
    pantry: ref.watch(pantryProvider).value ?? const [],
    purchases: ref.watch(purchasesProvider).value ?? const [],
    catalog: ref.watch(catalogProvider).value ?? const Catalog([]),
  ),
);
