/// Links abbreviated receipt descriptions to the shopping list and the pantry.
library;

import 'dart:math' as math;

import '../../core/format.dart';
import '../../core/models.dart';
import 'receipt_rows.dart' show levenshtein;

/// Below this the item stays unlinked and the user chooses.
const matchThreshold = 0.70;

/// Two different products this close are a tie: the user chooses.
const _tieMargin = 0.06;

/// Usual supermarket abbreviations (normalized) -> full words.
const _abbreviations = <String, String>{
  'lte': 'leite', 'lt': 'leite', 'lei': 'leite', 'int': 'integral', //
  'integ': 'integral', 'desn': 'desnatado', 'desnat': 'desnatado',
  'semi': 'semidesnatado', 'semid': 'semidesnatado', 'cond': 'condensado',
  'condens': 'condensado', 'crm': 'creme', 'cr': 'creme', 'cre': 'creme',
  'arr': 'arroz', 'feij': 'feijao', 'fej': 'feijao', 'fj': 'feijao', //
  'pto': 'preto', 'pt': 'preto', 'car': 'carioca', 'carioq': 'carioca',
  'acuc': 'acucar', 'ac': 'acucar', 'refin': 'refinado', 'cf': 'cafe',
  'trad': 'tradicional', 'macar': 'macarrao', 'mac': 'macarrao', //
  'espag': 'espaguete', 'paraf': 'parafuso', 'far': 'farinha', //
  'farin': 'farinha', 'trig': 'trigo', 'mand': 'mandioca', 'ol': 'oleo',
  'sj': 'soja', 'azt': 'azeite', 'az': 'azeite', 'ext': 'extrato', //
  'extr': 'extrato', 'mol': 'molho', 'mlh': 'molho', 'tom': 'tomate', //
  'maion': 'maionese', 'most': 'mostarda', 'ketch': 'ketchup', //
  'catchup': 'ketchup', 'bisc': 'biscoito', 'bol': 'bolacha', //
  'rech': 'recheado', 'choc': 'chocolate', 'achoc': 'achocolatado', //
  'achocol': 'achocolatado', 'gelat': 'gelatina', 'ferm': 'fermento', //
  'qjo': 'queijo', 'qj': 'queijo', 'qujo': 'queijo', 'muss': 'mussarela',
  'mus': 'mussarela', 'mussa': 'mussarela', 'mucarela': 'mussarela', //
  'mozarela': 'mussarela', 'prat': 'prato', 'pres': 'presunto', //
  'presun': 'presunto', 'mort': 'mortadela', 'mortad': 'mortadela', //
  'sals': 'salsicha', 'ling': 'linguica', 'lig': 'linguica', //
  'tosc': 'toscana', 'req': 'requeijao', 'requ': 'requeijao', //
  'iog': 'iogurte', 'iogte': 'iogurte', 'mant': 'manteiga', //
  'marg': 'margarina', 'fgo': 'frango', 'frg': 'frango', 'frgo': 'frango',
  'pei': 'peito', 'peit': 'peito', 'bov': 'bovina', 'sui': 'suino', //
  'crn': 'carne', 'moid': 'moida', 'fil': 'file', 'ban': 'banana', //
  'bat': 'batata', 'ceb': 'cebola', 'cen': 'cenoura', 'lar': 'laranja',
  'refrig': 'refrigerante', 'refri': 'refrigerante', 'ref': 'refrigerante',
  'guar': 'guarana', 'cerv': 'cerveja', 'cer': 'cerveja', 'sc': 'suco', //
  'ag': 'agua', 'min': 'mineral', 'sg': 'gas', 'cg': 'gas', //
  'det': 'detergente', 'deterg': 'detergente', 'desinf': 'desinfetante', //
  'desif': 'desinfetante', 'amac': 'amaciante', 'sanit': 'sanitaria', //
  'sab': 'sabao', 'sbt': 'sabonete', 'sabon': 'sabonete', 'liq': 'liquido',
  'alv': 'alvejante', 'esp': 'esponja', 'limp': 'limpador', //
  'pap': 'papel', 'pp': 'papel', 'hig': 'higienico', 'toal': 'toalha', //
  'guard': 'guardanapo', 'sh': 'shampoo', 'shamp': 'shampoo', //
  'xampu': 'shampoo', 'condic': 'condicionador', 'dent': 'dental', //
  'desod': 'desodorante', 'abs': 'absorvente', 'frald': 'fralda', //
  'rac': 'racao', 'cong': 'congelado', 'hamb': 'hamburguer', //
  'fr': 'frances', 'franc': 'frances', 'fco': 'frances', //
  'form': 'forma', 'fat': 'fatiado', 'ral': 'ralado', 'inst': 'instantaneo',
  'br': 'branco', 'bco': 'branco', 'verm': 'vermelho', 'vde': 'verde', //
  'ovo': 'ovos', 'choco': 'chocolate', 'org': 'organico',
};

/// Words that only mean something together become one token.
const _phrases = <String, String>{
  'creme dental': 'pasta_dente',
  'pasta de dente': 'pasta_dente',
  'papel toalha': 'papel_toalha',
  'papel higienico': 'papel_higienico',
  'agua sanitaria': 'agua_sanitaria',
  'leite condensado': 'leite_condensado',
  'leite coco': 'leite_coco',
  'creme leite': 'creme_leite',
  'pao queijo': 'pao_queijo',
  'batata doce': 'batata_doce',
};

const _noise = {
  'de', 'da', 'do', 'em', 'com', 'c', 'p', 'para', 'e', 'a', 'o', 's', //
  'tipo', 'tp', 't', 'un', 'und', 'pct', 'pc', 'cx', 'kg', 'g', 'gr', 'ml',
  'l', 'gfa', 'pet', 'lata', 'sache', 'emb', 'tradicional', 'bdj', 'granel',
};

/// Words that make it another product, or a variant that matters.
const _variants = {
  'integral': 0.12, 'desnatado': 0.12, 'semidesnatado': 0.12, //
  'preto': 0.12, 'carioca': 0.12, 'zero': 0.10, 'diet': 0.12, 'light': 0.10,
  'po': 0.35, 'coco': 0.35, 'condensado': 0.40, 'fermentado': 0.35, //
  'soja': 0.30, 'extrato': 0.30, 'molho': 0.30, 'congelado': 0.15, //
  'palha': 0.35, 'frita': 0.30, 'doce': 0.30, 'suco': 0.35, 'pele': 0.0, //
  'gato': 0.4, 'gatos': 0.4, 'caes': 0.4, 'liquido': 0.2, 'barra': 0.2, //
};

/// Lowercase words, abbreviations expanded, sizes and noise removed.
List<String> matchTokens(String text) {
  // The bounds keep a long run of digits from taking quadratic time.
  final base = normalizeName(
    text.length > 200 ? text.substring(0, 200) : text,
  )
      .replaceAll(RegExp(r'(?<!\d)\d{1,20}(?:[.,]\d+)?\s*(?:kg|g|gr|mg|ml|l|lt|un|mt?|cm)?\b'), ' ')
      .replaceAll(RegExp(r'[^a-z ]'), ' ')
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .map((t) => _abbreviations[t] ?? t)
      .where((t) => !_noise.contains(t) && t.length > 1)
      .toList();
  // "SAB PO" is powder soap, "AG SANIT" and "PAP HIG" become one word each.
  var joined = base.join(' ');
  _phrases.forEach((from, to) {
    final key = from.replaceAll(' de ', ' ');
    joined = joined.replaceAll(RegExp('\\b$key\\b'), to);
  });
  return joined.split(' ').where((t) => t.isNotEmpty).toList();
}

/// "LTE INTEG TIROL 1L" -> "Leite integral tirol 1l": only expands what is in
/// the abbreviation table, as a starting point for a new pantry item.
String readableName(String description) {
  final words = [
    for (final w in description.trim().split(RegExp(r'\s+')))
      _abbreviations[normalizeName(w)] ?? w.toLowerCase(),
  ].join(' ');
  return words.isEmpty ? '' : words[0].toUpperCase() + words.substring(1);
}

double _tokenSimilarity(String a, String b) {
  if (a == b) return 1;
  if (a.contains('_') || b.contains('_')) return 0;
  final shorter = a.length < b.length ? a : b;
  final longer = a.length < b.length ? b : a;
  // Plural.
  if (longer == '${shorter}s' || longer == '${shorter}es') return 1;
  if (shorter.length >= 3 && longer.startsWith(shorter)) {
    return shorter.length / longer.length >= .5 ? .9 : .8;
  }
  if (shorter.length >= 5) {
    final s = 1 - levenshtein(a, b) / longer.length;
    if (s >= .75) return s;
  }
  return 0;
}

/// 0..1: how likely the receipt line [description] is the product [name].
double matchScore(String description, String name) {
  if (normalizeName(description) == normalizeName(name)) return 1;
  final receipt = matchTokens(description), product = matchTokens(name);
  if (receipt.isEmpty || product.isEmpty) return 0;

  double bestFor(String t, List<String> others) =>
      others.fold(0.0, (m, o) => math.max(m, _tokenSimilarity(t, o)));

  // Every word of the (usually short) product name should be on the receipt;
  // the first one says what the product is and weighs double.
  var covered = 0.0, weights = 0.0;
  for (var i = 0; i < product.length; i++) {
    final w = i == 0 ? 2.0 : 1.0;
    covered += w * bestFor(product[i], receipt);
    weights += w;
  }
  var score = .92 * covered / weights;

  // What the receipt has beyond the name is mostly brand, a small doubt.
  final explained =
      receipt.fold(0.0, (s, t) => s + bestFor(t, product)) / receipt.length;
  score += .08 * explained;

  // "CREME DE LEITE" is not "leite": the leading words must agree.
  if (_tokenSimilarity(receipt.first, product.first) < .75) score *= .72;

  for (final MapEntry(key: word, value: penalty) in _variants.entries) {
    final onReceipt = receipt.any((t) => t == word);
    final onProduct = product.any((t) => t == word);
    if (onReceipt && !onProduct) score -= penalty;
  }
  return score.clamp(0.0, .99);
}

class MatchCandidate {
  const MatchCandidate({
    required this.name,
    required this.score,
    this.pantryItemId,
    this.listItemId,
    this.boughtIndex,
  });
  final String name;
  final double score;
  final String? pantryItemId, listItemId;

  /// Position in the purchase closed from the list, when it was ticked there.
  final int? boughtIndex;
}

class ReceiptMatcher {
  /// [history] teaches the links the user already confirmed: the same
  /// description bought before goes straight to the same pantry item.
  ReceiptMatcher({
    required this.pantry,
    required this.list,
    List<Purchase> history = const [],
    this.bought = const [],
  }) {
    final known = {for (final p in pantry) p.id};
    // Newest first, so the latest choice wins.
    for (final purchase in history) {
      if (purchase.source != PurchaseSource.receipt) continue;
      for (final item in purchase.items) {
        final id = item.pantryItemId;
        if (id != null && known.contains(id)) {
          _learned.putIfAbsent(normalizeName(item.name), () => id);
        }
      }
    }
  }

  final List<PantryItem> pantry;
  final List<ListItem> list;

  /// Items ticked in the shopping this receipt belongs to, when known.
  final List<PurchaseItem> bought;
  final _learned = <String, String>{};

  /// Best first. A list item linked to the pantry and its pantry item are the
  /// same candidate, and so is the item ticked in the shopping. [totalCents]
  /// helps only with ticked items: the same price settles a partial name.
  List<MatchCandidate> rank(String description, {int? totalCents}) {
    final learned = _learned[normalizeName(description)];
    final known = {for (final p in pantry) p.id};
    final byPantry = <String, ListItem>{
      for (final l in list.reversed)
        if (l.pantryItemId != null && known.contains(l.pantryItemId))
          l.pantryItemId!: l,
    };
    final boughtByPantry = <String, int>{
      for (var i = bought.length - 1; i >= 0; i--)
        if (known.contains(bought[i].pantryItemId)) bought[i].pantryItemId!: i,
    };

    double boughtScore(int index, double nameScore) {
      final item = bought[index];
      final s = math.max(nameScore, matchScore(description, item.name));
      final samePrice = totalCents != null && item.totalCents == totalCents;
      if (samePrice && s >= .5) return math.max(s, .95);
      // Already bought today: wins a tie, but does not rescue a weak name.
      return s >= matchThreshold ? math.min(1, s + _tieMargin) : s;
    }

    MatchCandidate fromPantry(PantryItem p) {
      final listed = byPantry[p.id];
      final index = boughtByPantry[p.id];
      var score = matchScore(description, p.name);
      if (listed != null) {
        score = math.max(score, matchScore(description, listed.name));
      }
      if (index != null) score = boughtScore(index, score);
      return MatchCandidate(
        name: p.name,
        pantryItemId: p.id,
        listItemId: listed?.id,
        boughtIndex: index,
        score: p.id == learned ? 1 : score,
      );
    }

    final out = <MatchCandidate>[
      for (final p in pantry) fromPantry(p),
      for (var i = 0; i < bought.length; i++)
        if (!known.contains(bought[i].pantryItemId))
          MatchCandidate(
            name: bought[i].name,
            boughtIndex: i,
            score: boughtScore(i, 0),
          ),
      for (final l in list)
        if (l.pantryItemId == null || !known.contains(l.pantryItemId))
          MatchCandidate(
            name: l.name,
            listItemId: l.id,
            score: matchScore(description, l.name),
          ),
    ];
    out.sort((a, b) {
      final c = b.score.compareTo(a.score);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    return out;
  }

  /// Null when nothing is good enough, or when it is a tie.
  MatchCandidate? best(String description, {int? totalCents}) {
    final ranked = rank(description, totalCents: totalCents);
    if (ranked.isEmpty || ranked.first.score < matchThreshold) return null;
    final first = ranked.first;
    // Same name kept in the pantry, typed on the list or ticked: one product.
    MatchCandidate? pantryItem, listItem, boughtItem, rival;
    for (final c in ranked) {
      if (normalizeName(c.name) != normalizeName(first.name)) {
        rival ??= c;
      } else {
        if (c.pantryItemId != null) {
          if (pantryItem != null) rival ??= c;
          pantryItem ??= c;
        }
        if (c.listItemId != null) listItem ??= c;
        if (c.boughtIndex != null) boughtItem ??= c;
      }
    }
    if (rival != null &&
        first.score < 1 &&
        first.score - rival.score < _tieMargin - 1e-9) {
      return null;
    }
    return MatchCandidate(
      name: first.name,
      score: first.score,
      pantryItemId: first.pantryItemId ?? pantryItem?.pantryItemId,
      listItemId: first.listItemId ?? listItem?.listItemId,
      boughtIndex: first.boughtIndex ?? boughtItem?.boughtIndex,
    );
  }
}
