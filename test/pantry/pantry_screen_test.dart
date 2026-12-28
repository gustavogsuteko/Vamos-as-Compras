import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vamos_as_compras/core/catalog.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/local/local_repositories.dart';
import 'package:vamos_as_compras/data/providers.dart';
import 'package:vamos_as_compras/features/pantry/pantry.dart';
import 'package:vamos_as_compras/features/prices/product_image_service.dart';
import 'package:vamos_as_compras/theme/app_theme.dart';
import 'package:vamos_as_compras/widgets/widgets.dart';

const cafe = PantryItem(
  id: 'cafe',
  name: 'Café',
  category: 'mercearia',
  unit: 'pct',
  qty: 3,
  minQty: 1,
  targetQty: 4,
  emoji: '☕',
);
const leite = PantryItem(
  id: 'leite',
  name: 'Leite',
  category: 'frios',
  qty: 1,
  minQty: 2,
  targetQty: 6,
);

class FakeImages extends ProductImageService {
  FakeImages(this.results)
    : super(MockClient((_) async => http.Response('', 500)));
  /// Null: the site refuses to answer.
  final List<ProductImage>? results;
  final searches = <String>[];

  @override
  Future<List<ProductImage>> search(String name, {int limit = 6}) async {
    searches.add(name);
    return results ?? (throw const ProductImagesUnavailable());
  }
}

final catalog = Catalog.fromJson(
  File('assets/data/catalogo.json').readAsStringSync(),
);

/// The real local repository, so the whole path down to storage is exercised.
late HouseRepository repo;
late LocalBackend backend;
var images = FakeImages(const []);

Future<void> open(
  WidgetTester tester,
  List<PantryItem> items, {
  ThemeData? theme,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  backend = await LocalBackend.open();
  repo = backend.openHouse(localUser).repository;
  for (final i in items) {
    repo.savePantryItem(i, isNew: true);
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        backendProvider.overrideWithValue(backend),
        // The asset bundle's cache does not survive from one test to the next.
        catalogProvider.overrideWith((ref) async => catalog),
        productImageServiceProvider.overrideWithValue(images),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const PantryScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

double stock(String id) => backend.store.pantry[id]!.qty;
Iterable<Movement> get moves => backend.store.movements.values;

Finder withdrawButton(String id) => find.descendant(
  of: find.byKey(ValueKey('item:$id')),
  matching: find.byType(FilledButton),
);

void main() {
  setUp(() => images = FakeImages(const []));

  testWidgets('retira 1 com um toque, registra e desfaz', (tester) async {
    await open(tester, [cafe]);
    expect(find.textContaining('3 de 4 pct'), findsOneWidget);

    await tester.tap(withdrawButton('cafe'));
    await tester.pumpAndSettle();
    expect(stock('cafe'), 2);
    expect(find.textContaining('2 de 4 pct'), findsOneWidget);
    expect(moves.single.delta, -1);
    expect(moves.single.type, MovementType.withdrawal);
    expect(find.text('Você retirou 1 pct de Café'), findsOneWidget);

    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(stock('cafe'), 3);
    expect(moves, hasLength(2));
  });

  testWidgets('toques rápidos não se perdem', (tester) async {
    await open(tester, [cafe]);
    await tester.tap(withdrawButton('cafe'));
    await tester.tap(withdrawButton('cafe'));
    await tester.pumpAndSettle();
    expect(stock('cafe'), 1);
  });

  testWidgets('em zero avisa, não retira e deixa corrigir', (tester) async {
    await open(tester, [cafe.copyWith(qty: 0)]);
    await tester.tap(withdrawButton('cafe'));
    await tester.pumpAndSettle();
    expect(find.text('Aqui consta zero'), findsOneWidget);
    expect(moves, isEmpty);

    await tester.enterText(find.byType(TextField).last, '5');
    await tester.tap(find.text('Corrigir'));
    await tester.pumpAndSettle();
    expect(stock('cafe'), 5);
    expect(moves.single.type, MovementType.adjustment);
    expect(moves.single.delta, 5);
  });

  testWidgets('estoque negativo aparece como 0 e pede contagem', (
    tester,
  ) async {
    await open(tester, [cafe.copyWith(qty: -1)]);
    expect(
      find.textContaining('0 de 4 pct · Confira a contagem'),
      findsOneWidget,
    );
    await tester.tap(find.text('Café'));
    await tester.pumpAndSettle();
    expect(find.text('Em casa: 0 pct'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '2');
    await tester.tap(find.text('Corrigir'));
    await tester.pumpAndSettle();
    expect(stock('cafe'), 2);
    expect(moves.single.delta, 3);
  });

  testWidgets('folha: não deixa retirar mais do que há', (tester) async {
    await open(tester, [cafe.copyWith(qty: 1)]);
    await tester.tap(find.text('Café'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Aumentar Café'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.textContaining('Constam só 1 pct'), findsOneWidget);
    await tester.tap(find.text('Retirar 2 pct'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(stock('cafe'), 1);
  });

  testWidgets('excluir e desfazer recria com id e quantidade', (tester) async {
    await open(tester, [cafe]);
    await tester.tap(find.text('Café'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();
    expect(backend.store.pantry, isEmpty);
    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(stock('cafe'), 3);
    expect(find.text('Café'), findsOneWidget);
  });

  testWidgets('busca e filtro acabando', (tester) async {
    await open(tester, [cafe, leite]);
    await tester.tap(find.text('Acabando (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Leite'), findsOneWidget);
    expect(find.text('Café'), findsNothing);
    await tester.tap(find.text('Tudo'));
    await tester.enterText(find.byType(TextField), 'CAFE');
    await tester.pumpAndSettle();
    expect(find.text('Café'), findsOneWidget);
    expect(find.text('Leite'), findsNothing);
  });

  testWidgets('movimentações mostram quem e desfazem uma vez', (tester) async {
    await open(tester, [cafe]);
    repo.movePantry(cafe, -2, MovementType.withdrawal);
    await tester.tap(find.byTooltip('Movimentações'));
    await tester.pumpAndSettle();
    expect(find.text('Você retirou 2 pct de Café'), findsOneWidget);
    expect(find.text('Hoje'), findsOneWidget);
    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(stock('cafe'), 3);
    expect(find.text('Desfazer'), findsNothing);
    expect(find.textContaining('desfeito'), findsNWidgets(2));
  });

  testWidgets('sugestões vão para a lista com vínculo e desfazem', (
    tester,
  ) async {
    await open(tester, [cafe, leite]);
    await tester.tap(find.text('1 item para comprar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Resta 1 un, mínimo 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Aumentar Leite'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.tap(find.text('Adicionar 1 item'));
    await tester.pumpAndSettle();
    final line = backend.store.list.values.single;
    expect(line.pantryItemId, 'leite');
    expect(line.qty, 6);
    expect(find.text('1 item para comprar'), findsNothing);
    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(backend.store.list, isEmpty);
  });

  testWidgets('sugestão soma à linha existente em vez de duplicar', (
    tester,
  ) async {
    await open(tester, [leite]);
    repo.addListItems([
      ListItem(id: 'l', name: 'leite', qty: 2, createdAt: DateTime.now()),
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 item para comprar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adicionar 1 item'));
    await tester.pumpAndSettle();
    final line = backend.store.list.values.single;
    expect(line.qty, 5);
    expect(line.pantryItemId, 'leite');
  });

  testWidgets('cadastro completa pelo catálogo', (tester) async {
    await open(tester, []);
    await tester.tap(find.text('Adicionar item'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'banan');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Banana'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Salvar'));
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    final item = backend.store.pantry.values.single;
    expect(
      (item.name, item.unit, item.category, item.emoji),
      ('Banana', 'kg', 'hortifruti', '🍌'),
    );
    expect(images.searches, isEmpty);
  });

  Future<void> openNew(WidgetTester tester, String name) async {
    await open(tester, []);
    await tester.tap(find.text('Adicionar item'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, name);
    await tester.pumpAndSettle();
  }

  Future<PantryItem> save(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Salvar'));
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    return backend.store.pantry.values.single;
  }

  testWidgets('não repete a faixa de sincronização da home', (tester) async {
    await open(tester, [cafe]);
    expect(find.byType(SyncBanner), findsNothing);
  });

  testWidgets('sugestões mostram o nome inteiro', (tester) async {
    await openNew(tester, 'arr');
    final labels = find.descendant(
      of: find.byType(ActionChip),
      matching: find.textContaining('Arroz'),
    );
    expect(labels, findsNWidgets(2));
    for (final element in labels.evaluate()) {
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byWidget(element.widget),
          matching: find.byType(RichText),
        ),
      );
      // Only the bundled font in the label: no emoji to change its width.
      expect(text.text.toPlainText(), matches(RegExp(r'^[A-Za-zÀ-ú ]+$')));
      expect(
        text.size.width,
        greaterThanOrEqualTo(text.getMaxIntrinsicWidth(double.infinity)),
      );
    }
  });

  testWidgets('nome digitado preenche categoria e unidade ao vivo', (
    tester,
  ) async {
    await openNew(tester, 'arroz');
    expect(find.text('Mercearia'), findsOneWidget);
    expect(find.text('kg'), findsOneWidget);
    final item = await save(tester);
    expect((item.name, item.category, item.unit), ('Arroz', 'mercearia', 'kg'));
  });

  testWidgets('nome que deixa de bater volta ao padrão', (tester) async {
    await openNew(tester, 'arroz');
    await tester.enterText(find.byType(TextField).first, 'arruela');
    await tester.pumpAndSettle();
    expect(find.text('Outros'), findsOneWidget);
    expect(find.text('un'), findsOneWidget);
    final item = await save(tester);
    expect((item.name, item.category, item.unit), ('Arruela', 'outros', 'un'));
  });

  testWidgets('escolha da pessoa vence o catálogo', (tester) async {
    await openNew(tester, 'xyz');
    await tester.ensureVisible(find.text('Outros'));
    await tester.tap(find.text('Outros'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Limpeza').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'arroz');
    await tester.pumpAndSettle();
    expect(find.text('Limpeza'), findsOneWidget);
    final item = await save(tester);
    expect((item.category, item.unit), ('limpeza', 'kg'));
  });

  Future<void> openEdit(WidgetTester tester) async {
    await tester.tap(find.text('Café'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();
  }

  testWidgets('foto: busca só ao toque, grava url e mostra o crédito', (
    tester,
  ) async {
    const credit = 'Foto: Open Food Facts, CC BY-SA';
    const url = 'https://images.openfoodfacts.org/cafe.jpg';
    images = FakeImages(const [
      ProductImage(url: url, productName: 'Café torrado', credit: credit),
    ]);
    await open(tester, [cafe]);
    await openEdit(tester);
    expect(images.searches, isEmpty);
    await tester.tap(find.text('Buscar foto'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(images.searches, ['Café']);
    await tester.tap(find.byKey(const ValueKey(url)));
    await tester.pump();
    await tester.ensureVisible(find.text('Salvar'));
    await tester.tap(find.text('Salvar'));
    await tester.pump(const Duration(seconds: 1));
    final saved = backend.store.pantry['cafe']!;
    expect(saved.imageUrl, url);
    expect(saved.imageCredit, credit);
    expect(saved.qty, 3);

    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Café'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(credit), findsOneWidget);
  });

  testWidgets('foto: sem resultado avisa e mantém o emoji', (tester) async {
    await open(tester, [cafe]);
    await openEdit(tester);
    await tester.tap(find.text('Buscar foto'));
    await tester.pumpAndSettle();
    expect(find.textContaining('O emoji continua'), findsOneWidget);
    await tester.ensureVisible(find.text('Salvar'));
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(backend.store.pantry['cafe']!.emoji, '☕');
    expect(backend.store.pantry['cafe']!.imageUrl, isNull);
  });

  testWidgets('foto: recusa do site não é dita como "não achei"', (
    tester,
  ) async {
    images = FakeImages(null);
    await open(tester, [cafe]);
    await openEdit(tester);
    await tester.tap(find.text('Buscar foto'));
    await tester.pumpAndSettle();
    expect(find.textContaining('não respondeu agora'), findsOneWidget);
    expect(find.textContaining('Não achei'), findsNothing);
    expect(find.text('Buscar foto'), findsOneWidget);
  });

  testWidgets('500 itens: só monta as linhas visíveis', (tester) async {
    await open(tester, [
      for (var i = 0; i < 500; i++)
        PantryItem(id: 'i$i', name: 'Item $i', qty: 5, targetQty: 5),
    ]);
    expect(find.byType(PantryRow).evaluate().length, lessThan(30));
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -3000),
      5000,
    );
    await tester.pumpAndSettle();
    expect(find.byType(PantryRow).evaluate().length, lessThan(30));
  });

  for (final (name, theme) in [
    ('claro', AppTheme.light),
    ('escuro', AppTheme.dark),
  ]) {
    testWidgets('acessível no tema $name, com fonte grande', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, [cafe, leite], theme: theme());
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
      await open(tester, [cafe, leite], theme: theme(), textScale: 2);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Leite'),
        100,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leite'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Editar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar'));
      await tester.pumpAndSettle();
      expect(find.text('Editar item'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
