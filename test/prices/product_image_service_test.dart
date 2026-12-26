import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vamos_as_compras/features/prices/product_image_service.dart';

// Simulated answers only: the real host was never reached from here.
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
    final image = (await service.find('Café (em pó)'))!;
    expect(image.url, photo);
    expect(image.productName, 'Café Torrado');
    expect(image.credit, contains('CC BY-SA'));
    expect(image.credit, contains('/product/789'));
    expect(sent.url.host, 'world.openfoodfacts.org');
    expect(sent.url.queryParameters['search_terms'], 'Café');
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

  test('qualquer falha vira resultado vazio', () async {
    expect(await answering('', status: 503).find('arroz'), isNull);
    expect(await answering('<html>').find('arroz'), isNull);
    expect(await answering({'x': 1}).find('arroz'), isNull);
    expect(await answering([]).find('arroz'), isNull);
    final offline = ProductImageService(
      MockClient((_) async => throw http.ClientException('offline')),
    );
    expect(await offline.find('arroz'), isNull);
  });

  test('nome vazio não faz requisição', () async {
    final service = ProductImageService(
      MockClient((_) async => fail('não deveria chamar')),
    );
    expect(await service.find('  '), isNull);
  });
}
