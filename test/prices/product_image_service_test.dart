import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vamos_as_compras/features/prices/product_image_service.dart';

// Simulated answers, in the format seen on the real site.
const photo = 'https://images.openfoodfacts.org/images/products/1/f.200.jpg';

ProductImageService answering(Object? body, {int status = 200}) =>
    ProductImageService(
      MockClient(
        (_) async => http.Response.bytes(
          utf8.encode(body is String ? body : jsonEncode(body)),
          status,
        ),
      ),
    );

Map<String, Object?> product(String name, {String? url = photo}) => {
  'code': '789',
  'product_name': name,
  'image_front_small_url': url,
};

void main() {
  test('devolve foto e crédito, e só envia o nome do produto', () async {
    late http.Request sent;
    final service = ProductImageService(
      MockClient((r) async {
        sent = r;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'products': [product('Café Torrado')],
            }),
          ),
          200,
        );
      }),
    );
    final image = (await service.search('Café (em pó)')).single;
    expect(image.url, photo);
    expect(image.productName, 'Café Torrado');
    expect(image.credit, contains('CC BY-SA'));
    expect(image.credit, contains('/product/789'));
    expect(sent.url.host, 'world.openfoodfacts.org');
    expect(sent.url.queryParameters['search_terms'], 'Café');
    expect(sent.url.queryParameters['tag_0'], 'brazil');
    expect(sent.headers['User-Agent'], isNot(contains('@')));
  });

  test('descarta outro produto, sem foto e endereço estranho', () async {
    final service = answering({
      'products': [
        product('Biscoito'),
        product('Arroz A', url: null),
        product('Arroz B', url: 'http://images.openfoodfacts.org/a.jpg'),
        product('Arroz C', url: 'https://example.com/a.jpg'),
        product('Arroz D'),
      ],
    });
    expect((await service.search('arroz')).map((i) => i.productName), [
      'Arroz D',
    ]);
  });

  test('compara palavras desde o começo', () async {
    final service = answering({
      'products': [product('Nescafé Classic'), product('Cafés do Brasil')],
    });
    expect((await service.search('café')).map((i) => i.productName), [
      'Cafés do Brasil',
    ]);
  });

  test('sem foto é vazio; recusa, falha e resposta estranha avisam', () async {
    expect(await answering({'products': []}).search('arroz'), isEmpty);
    final unavailable = throwsA(isA<ProductImagesUnavailable>());
    var calls = 0;
    final refused = ProductImageService(
      MockClient((_) async {
        calls++;
        return http.Response('<html>', 503);
      }),
    );
    await expectLater(refused.search('arroz'), unavailable);
    expect(calls, 1, reason: 'não insiste quando o site recusa');
    for (final body in ['<html>', {'x': 1}, <Object>[]]) {
      await expectLater(answering(body).search('arroz'), unavailable);
    }
    final offline = ProductImageService(
      MockClient((_) async => throw http.ClientException('offline')),
    );
    await expectLater(offline.search('arroz'), unavailable);
  });

  test('nome vazio não faz requisição', () async {
    final service = ProductImageService(
      MockClient((_) async => fail('não deveria chamar')),
    );
    expect(await service.search('  '), isEmpty);
  });
}
