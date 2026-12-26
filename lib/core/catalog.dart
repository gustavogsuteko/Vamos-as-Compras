import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'format.dart';

/// Aisle order used everywhere a list is grouped.
const categories = <String, String>{
  'hortifruti': 'Hortifrúti',
  'carnes': 'Carnes',
  'frios': 'Frios e laticínios',
  'padaria': 'Padaria',
  'mercearia': 'Mercearia',
  'bebidas': 'Bebidas',
  'congelados': 'Congelados',
  'limpeza': 'Limpeza',
  'higiene': 'Higiene',
  'pet': 'Pet',
  'outros': 'Outros',
};

class CatalogProduct {
  CatalogProduct({
    required this.id,
    required this.name,
    required this.category,
    required this.unit,
    required this.emoji,
    required List<String> synonyms,
  }) : keys = [normalizeName(name), ...synonyms.map(normalizeName)];

  final String id, name, category, unit, emoji;

  /// Normalized name followed by normalized synonyms.
  final List<String> keys;
}

class Catalog {
  const Catalog(this.products);
  final List<CatalogProduct> products;

  factory Catalog.fromJson(String json) => Catalog([
        for (final p in jsonDecode(json) as List)
          CatalogProduct(
            id: p['id'] as String,
            name: p['nome'] as String,
            category: p['categoria'] as String,
            unit: p['unidade'] as String,
            emoji: p['emoji'] as String,
            synonyms: List<String>.from(p['sinonimos'] as List),
          ),
      ]);

  CatalogProduct? exact(String text) {
    final q = normalizeName(text);
    for (final p in products) {
      if (p.keys.contains(q)) return p;
    }
    return null;
  }

  /// Best matches first: whole name, then prefix, then word prefix.
  List<CatalogProduct> search(String text, {int limit = 8}) {
    final q = normalizeName(text);
    if (q.isEmpty) return const [];
    final scored = <(int, CatalogProduct)>[];
    for (final p in products) {
      var best = 99;
      for (final k in p.keys) {
        final s = k == q
            ? 0
            : k.startsWith(q)
                ? 1
                : k.contains(' $q')
                    ? 2
                    : 99;
        if (s < best) best = s;
      }
      if (best < 99) scored.add((best, p));
    }
    scored.sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.name.length.compareTo(b.$2.name.length);
    });
    return [for (final s in scored.take(limit)) s.$2];
  }
}

final catalogProvider = FutureProvider<Catalog>((ref) async =>
    Catalog.fromJson(
        await rootBundle.loadString('assets/data/catalogo.json')));
