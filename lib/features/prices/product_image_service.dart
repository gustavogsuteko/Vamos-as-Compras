import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/format.dart';

class ProductImage {
  const ProductImage({
    required this.url,
    required this.productName,
    required this.credit,
  });

  final String url, productName;

  /// Ready for `PantryItem.imageCredit`. The licence requires showing it
  /// wherever the photo's details are shown.
  final String credit;
}

/// Looks for a product photo on Open Food Facts.
///
/// Call it ONLY when the user asks for a photo: the typed product name leaves
/// the device, and the search endpoint has a low rate limit, so it must not
/// back an autocomplete. Nothing else about the user or the house is sent.
///
/// Checked live on 2026-12-27: the site answers part of the anonymous name
/// searches with 503, on purpose, to hold back scrapers. So there is no
/// automatic retry; the screen says that the site did not answer.
/// Offline, refused by the site or an answer that could not be read. Different
/// from an empty result, which means that no photo matches.
class ProductImagesUnavailable implements Exception {
  const ProductImagesUnavailable();
}

class ProductImageService {
  ProductImageService(this._client);

  final http.Client _client;

  static const _userAgent = 'VamosAsCompras/0.1 (shopping list app)';

  /// Throws [ProductImagesUnavailable].
  Future<List<ProductImage>> search(String name, {int limit = 6}) async {
    // "Mimosa (tangerina)" is searched as "Mimosa".
    final query = name.replaceAll(RegExp(r'\(.*?\)'), ' ').trim();
    final words = normalizeName(query).split(RegExp(r'[^a-z0-9]+'))
      ..removeWhere((w) => w.length < 3);
    if (words.isEmpty) return const [];
    try {
      final response = await _client
          .get(
            Uri.https('world.openfoodfacts.org', '/cgi/search.pl', {
              'search_terms': query,
              'search_simple': '1',
              'action': 'process',
              'json': '1',
              'page_size': '24',
              // Without it, most answers are European products.
              'tagtype_0': 'countries',
              'tag_contains_0': 'contains',
              'tag_0': 'brazil',
              'fields':
                  'code,product_name,product_name_pt,image_front_small_url',
            }),
            headers: const {'User-Agent': _userAgent},
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) throw const ProductImagesUnavailable();
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final found = <ProductImage>[];
      for (final p in body['products'] as List) {
        final image = _parse(p as Map, words);
        if (image != null) found.add(image);
        if (found.length == limit) break;
      }
      return found;
    } catch (_) {
      throw const ProductImagesUnavailable();
    }
  }

  static ProductImage? _parse(Map<Object?, Object?> p, List<String> words) {
    final names = [p['product_name_pt'], p['product_name']].whereType<String>();
    // A photo of another product is worse than the emoji.
    final name = names.where((n) {
      final parts = normalizeName(n).split(RegExp(r'[^a-z0-9]+'));
      // From the start of a word: "café" is not "Nescafé", but "banana" is
      // "bananas".
      return words.every((w) => parts.any((p) => p.startsWith(w)));
    }).firstOrNull;
    final url = Uri.tryParse('${p['image_front_small_url'] ?? ''}');
    if (name == null ||
        url == null ||
        url.scheme != 'https' ||
        !url.host.endsWith('.openfoodfacts.org')) {
      return null;
    }
    final code = '${p['code'] ?? ''}';
    final page = RegExp(r'^\d+$').hasMatch(code) ? '/product/$code' : '';
    return ProductImage(
      url: url.toString(),
      productName: name,
      credit:
          'Foto: Open Food Facts, CC BY-SA '
          '(https://world.openfoodfacts.org$page)',
    );
  }
}

final productImageServiceProvider = Provider<ProductImageService>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return ProductImageService(client);
});
