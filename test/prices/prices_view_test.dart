import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/data/providers.dart';
import 'package:vamos_as_compras/features/prices/prices_view.dart';

Purchase buy(String id, String market, int daysAgo, Map<String, int> cents) =>
    Purchase(
      id: id,
      market: market,
      at: DateTime.now().subtract(Duration(days: daysAgo)),
      items: [
        for (final e in cents.entries)
          PurchaseItem(name: e.key, qty: 1, unit: 'un', totalCents: e.value),
      ],
      totalCents: 0,
      source: PurchaseSource.list,
      byName: 'Ana',
    );

ListItem want(String name, {bool checked = false}) =>
    ListItem(id: name, name: name, checked: checked, createdAt: DateTime(2026));

Future<void> show(
  WidgetTester tester,
  List<Purchase> purchases, [
  List<ListItem> list = const [],
]) async {
  tester.view.physicalSize = const Size(360, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        purchasesProvider.overrideWith((ref) => Stream.value(purchases)),
        listProvider.overrideWith((ref) => Stream.value(list)),
      ],
      child: const MaterialApp(home: Scaffold(body: PricesView())),
    ),
  );
  await tester.pumpAndSettle();
}

final history = [
  buy('1', 'Condor', 40, {'Arroz': 2500, 'Café': 1500}),
  buy('2', 'Condor', 10, {'Arroz': 2700}),
  buy('3', 'Festval', 5, {'Arroz': 2900, 'Café': 1600}),
];

void main() {
  testWidgets('vazio explica a origem dos preços e mantém os atalhos', (
    tester,
  ) async {
    await show(tester, []);
    expect(find.text('Ainda não há preços'), findsOneWidget);
    expect(find.textContaining('Menor Preço'), findsOneWidget);
    expect(find.text('abre o site'), findsNWidgets(2));
  });

  testWidgets('mostra o melhor mercado só com o que falta comprar', (
    tester,
  ) async {
    await show(tester, history, [
      want('Arroz'),
      want('Café'),
      want('Sal'),
      want('Pão', checked: true),
    ]);
    expect(find.textContaining('Comparação com 2 de 3 itens'), findsOneWidget);
    expect(find.textContaining('42,00'), findsOneWidget);
    expect(find.textContaining('45,00'), findsOneWidget);
    expect(find.textContaining('(antigo)'), findsWidgets);
  });

  testWidgets('busca e abre a evolução do produto', (tester) async {
    await show(tester, history);
    await tester.enterText(find.byType(TextField), 'arr');
    await tester.pumpAndSettle();
    expect(find.text('Café'), findsNothing);
    await tester.tap(find.text('Arroz'));
    await tester.pumpAndSettle();
    expect(find.textContaining('8% mais caro'), findsOneWidget);
    expect(find.textContaining('todos os mercados'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('com menos de 3 compras não desenha gráfico', (tester) async {
    await show(tester, history);
    await tester.tap(find.text('Café'));
    await tester.pumpAndSettle();
    expect(
      find.text('Mais 1 compra e já dá para ver a evolução.'),
      findsOneWidget,
    );
  });
}
