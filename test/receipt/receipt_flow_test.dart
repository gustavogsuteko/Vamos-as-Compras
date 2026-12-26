/// Fluxo completo com OCR, câmera, QR e navegador falsos, mas com o
/// repositório local de verdade. Os cupons são sintéticos.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vamos_as_compras/core/catalog.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/local/local_repositories.dart';
import 'package:vamos_as_compras/data/providers.dart';
import 'package:vamos_as_compras/features/receipt/receipt_flow_screen.dart';
import 'package:vamos_as_compras/features/receipt/receipt_ocr.dart';
import 'package:vamos_as_compras/features/receipt/receipt_rows.dart';

import 'synthetic_receipts.dart';

class FakeOcr implements ReceiptOcr {
  FakeOcr(this.pages, {this.isSupported = true});
  final Map<String, List<OcrFragment>> pages;
  @override
  final bool isSupported;
  @override
  Future<List<OcrFragment>> read(String path) async =>
      pages[path] ?? (throw StateError('foto ilegível'));
  @override
  Future<void> dispose() async {}
}

class FakePhotos implements ReceiptPhotos {
  FakePhotos(this.next);
  final List<String> next;
  @override
  Future<List<String>> fromCamera() async =>
      next.isEmpty ? [] : [next.removeAt(0)];
  @override
  Future<List<String>> fromGallery() async => [];
  @override
  Future<List<String>> recover() async => [];
}

void main() {
  late HouseRepository repo;
  late LocalBackend backend;
  late List<Uri> opened;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    backend = await LocalBackend.open();
    repo = backend.openHouse(localUser).repository;
    opened = [];
  });

  Future<void> start(
    WidgetTester tester, {
    String receipt = '',
    List<String>? photos,
    Map<String, List<OcrFragment>>? pages,
    bool supported = true,
    String? qr,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(400, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        backendProvider.overrideWithValue(backend),
        catalogProvider.overrideWith((ref) async => const Catalog([])),
        receiptOcrProvider.overrideWithValue(FakeOcr(
            pages ?? {'a.jpg': photoOf(receipt, tilt: .02)},
            isSupported: supported)),
        receiptPhotosProvider
            .overrideWithValue(FakePhotos(photos ?? ['a.jpg'])),
        receiptQrScannerProvider.overrideWithValue((_) async => qr),
        receiptUrlOpenerProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return true;
        }),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const ReceiptFlowScreen(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> photoAndReview(WidgetTester tester) async {
    await tap(tester, 'Fotografar cupom');
    await tap(tester, 'Conferir itens');
  }

  // Local streams deliver through microtasks, so runAsync is not needed.
  Future<T> now<T>(WidgetTester tester, Stream<T> s) async =>
      await tester.runAsync(() => s.first) as T;

  testWidgets('foto → revisão → compra, despensa e lista atualizadas',
      (tester) async {
    repo.savePantryItem(
        const PantryItem(id: 'leite', name: 'Leite', unit: 'cx'),
        isNew: true);
    repo.savePantryItem(
        const PantryItem(id: 'banana', name: 'Banana', unit: 'kg'),
        isNew: true);
    repo.addListItems([
      ListItem(
          id: 'l-leite',
          name: 'Leite',
          pantryItemId: 'leite',
          createdAt: DateTime(2026)),
      ListItem(id: 'l-pilha', name: 'Pilhas', createdAt: DateTime(2026)),
    ]);
    await start(tester, receipt: oneRowReceipt);
    await photoAndReview(tester);

    expect(find.text('Tudo bate'), findsOneWidget);
    expect(find.text('Itens (4)'), findsOneWidget);
    expect(find.text('Na despensa: Leite'), findsOneWidget);
    expect(find.text('Sai da lista: Leite'), findsOneWidget);
    expect(find.text('Escolher na despensa'), findsNWidgets(2));

    // Rice becomes a new pantry item.
    await tester.tap(find.text('Escolher na despensa').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-pantry-name')), 'Arroz');
    await tap(tester, 'Criar na despensa');
    expect(find.text('Criar na despensa: Arroz'), findsOneWidget);

    await tap(tester, 'Salvar compra');
    expect(find.text('Compra salva'), findsOneWidget);

    final p = (await now(tester, repo.watchPurchases())).single;
    expect(p.id, syntheticKey());
    expect(p.receiptKey, syntheticKey());
    expect(p.source, PurchaseSource.receipt);
    expect(p.totalCents, 13000);
    expect(p.at, DateTime(2026, 12, 26, 10, 32, 15));
    expect(p.items.map((i) => i.totalCents), [5180, 5988, 273, 1849]);
    final pantry = {
      for (final i in await now(tester, repo.watchPantry())) i.name: i.qty,
    };
    expect(pantry, {'Arroz': 2, 'Banana': .456, 'Leite': 12});
    final list = await now(tester, repo.watchList());
    expect(list.map((l) => l.name), ['Pilhas']);
  });

  testWidgets('dúvidas no topo, edição e diferença visível', (tester) async {
    await start(tester,
        receipt: oneRowReceipt
            .replaceAll('|18,49|18,49', '|18,49|13,49')
            .replaceAll('0,456 KG X', '? KG X'));
    await photoAndReview(tester);

    expect(find.text('Confira estes 2'), findsOneWidget);
    expect(find.text('Diferença R\$\u00a05,00'), findsOneWidget);
    expect(find.text('Quantidade não lida'), findsOneWidget);
    final doubtY = tester.getTopLeft(find.text('CAFE PO TRAD 500G')).dy;
    expect(doubtY,
        lessThan(tester.getTopLeft(find.text('ARROZ BR TIPO1 5KG')).dy));

    await tap(tester, 'Salvar compra');
    expect(find.textContaining('Informe a quantidade'), findsOneWidget);

    await tap(tester, 'BANANA CATURRA');
    await tester.enterText(find.byKey(const Key('item-qty')), '0,456');
    await tap(tester, 'Pronto');
    await tap(tester, 'CAFE PO TRAD 500G');
    await tester.enterText(find.byKey(const Key('item-total')), '18,49');
    await tap(tester, 'Pronto');
    expect(find.text('Itens (4)'), findsOneWidget);
    expect(find.text('Tudo bate'), findsOneWidget);
  });

  testWidgets('salvar com dúvida pede confirmação', (tester) async {
    await start(tester,
        receipt: oneRowReceipt.replaceAll('|18,49|18,49', '|18,49|13,49'));
    await photoAndReview(tester);
    await tap(tester, 'Salvar compra');
    expect(find.textContaining('Ainda há 1 item'), findsOneWidget);
    await tap(tester, 'Voltar e conferir');
    expect(await now(tester, repo.watchPurchases()), isEmpty);
    await tap(tester, 'Está certo');
    expect(find.text('Itens (4)'), findsOneWidget);
    await tap(tester, 'Salvar compra');
    await tap(tester, 'Salvar assim');
    expect(await now(tester, repo.watchPurchases()), hasLength(1));
  });

  group('compra já fechada pela lista', () {
    // Milk: same product, other price. Coffee: only the name, no pantry link.
    // Candle: ticked, but not on the receipt.
    void closeFromList({int total = 12800, DateTime? at, String id = 'lista'}) {
      for (final (id, name, unit) in [
        ('leite', 'Leite', 'cx'),
        ('vela', 'Vela', 'un'),
      ]) {
        repo.savePantryItem(PantryItem(id: id, name: name, unit: unit),
            isNew: true);
      }
      repo.closePurchase(Purchase(
        id: id,
        market: 'Sintetico',
        at: at ?? DateTime(2026, 12, 26, 11),
        items: const [
          PurchaseItem(
              name: 'Leite',
              qty: 10,
              unit: 'cx',
              totalCents: 4990,
              pantryItemId: 'leite'),
          PurchaseItem(name: 'Café em pó', qty: 1, unit: 'pct'),
          PurchaseItem(
              name: 'Vela',
              qty: 2,
              unit: 'un',
              totalCents: 500,
              pantryItemId: 'vela'),
        ],
        totalCents: total,
        source: PurchaseSource.list,
        byName: 'Teste',
      ));
    }

    Future<Map<String, double>> stock(WidgetTester tester) async => {
          for (final i in await now(tester, repo.watchPantry())) i.id: i.qty,
        };
    String? selected(WidgetTester tester) => tester
        .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
        .groupValue;

    testWidgets('evidente: substitui, gasto conta uma vez e estoque ajusta',
        (tester) async {
      closeFromList();
      expect(await stock(tester), {'leite': 10, 'vela': 2});
      await start(tester, receipt: oneRowReceipt);
      await photoAndReview(tester);

      expect(
          find.text('Este cupom é da compra no Sintetico, de R\$\u00a0128,00?'),
          findsOneWidget);
      expect(selected(tester), 'lista');
      expect(find.text('Marcado R\$\u00a0128,00 · Cupom R\$\u00a0130,00'),
          findsOneWidget);
      expect(find.text('Vela · 2 un'), findsOneWidget);
      expect(
          find.text('Leite: marcado 10 cx por R\$\u00a049,90, '
              'cupom 12 cx por R\$\u00a059,88'),
          findsOneWidget);
      expect(find.text('ARROZ BR TIPO1 5KG, BANANA CATURRA'), findsOneWidget);
      expect(find.text('Somar os itens na despensa'), findsNothing);

      await tap(tester, 'Salvar compra');
      final p = (await now(tester, repo.watchPurchases())).single;
      expect(p.source, PurchaseSource.receipt);
      expect(p.replacesId, 'lista');
      expect(p.totalCents, 13000);
      expect(
          p.items.firstWhere((i) => i.name == 'LTE INTEG TIROL 1L').pantryItemId,
          'leite');
      final candle = p.items.firstWhere((i) => i.name == 'Vela');
      expect(candle.totalCents, isNull);
      expect(await stock(tester), {'leite': 12, 'vela': 2});
    });

    testWidgets('marcado fora do cupom sai do estoque só se o usuário quiser',
        (tester) async {
      closeFromList();
      await start(tester, receipt: oneRowReceipt);
      await photoAndReview(tester);
      await tap(tester, 'Vela · 2 un');
      expect(find.text('Vai sair da despensa'), findsOneWidget);
      await tap(tester, 'Salvar compra');
      final p = (await now(tester, repo.watchPurchases())).single;
      expect(p.items.any((i) => i.name == 'Vela'), isFalse);
      expect(await stock(tester), {'leite': 12, 'vela': 0});
    });

    testWidgets('é outra compra: soma tudo', (tester) async {
      closeFromList();
      await start(tester, receipt: oneRowReceipt);
      await photoAndReview(tester);
      await tap(tester, 'É outra compra');
      expect(find.text('Lista × cupom'), findsNothing);
      expect(find.text('Somar os itens na despensa'), findsOneWidget);
      await tap(tester, 'Salvar compra');
      final all = await now(tester, repo.watchPurchases());
      expect(all, hasLength(2));
      expect(all.every((p) => p.replacesId == null), isTrue);
      expect(await stock(tester), {'leite': 22, 'vela': 2});
    });

    testWidgets('véspera e total incompleto: os itens marcados bastam',
        (tester) async {
      closeFromList(total: 3000, at: DateTime(2026, 12, 25, 20));
      await start(tester, receipt: oneRowReceipt);
      await photoAndReview(tester);
      // 2 of 3 ticked items are on the receipt, so it is still evident.
      expect(selected(tester), 'lista');
    });

    testWidgets('sem indício nada vem marcado e salvar pede resposta',
        (tester) async {
      repo.closePurchase(Purchase(
        id: 'lista',
        market: 'Outro',
        at: DateTime(2026, 12, 25, 20),
        items: const [PurchaseItem(name: 'Pilhas', qty: 1, unit: 'un')],
        totalCents: 3000,
        source: PurchaseSource.list,
        byName: '',
      ));
      await start(tester, receipt: oneRowReceipt);
      await photoAndReview(tester);
      expect(selected(tester), isNull);
      await tap(tester, 'Salvar compra');
      expect(find.textContaining('Diga se este cupom'), findsOneWidget);
      expect(await now(tester, repo.watchPurchases()), hasLength(1));
      await tap(tester, 'Sim');
      await tap(tester, 'Salvar compra');
      expect((await now(tester, repo.watchPurchases())).single.replacesId,
          'lista');
    });

    testWidgets('substituída no outro celular durante a revisão',
        (tester) async {
      closeFromList();
      await start(tester, receipt: oneRowReceipt);
      await photoAndReview(tester);
      final original = (await now(tester, repo.watchPurchases())).single;
      repo.closePurchase(
        Purchase(
          id: 'outro',
          market: 'Sintetico',
          at: DateTime(2026, 12, 26),
          items: original.items,
          totalCents: 12800,
          source: PurchaseSource.receipt,
          byName: 'Outra pessoa',
          replacesId: original.id,
        ),
        replaces: original,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('já foi conferida com'), findsOneWidget);
      await tap(tester, 'Salvar compra');
      expect(await now(tester, repo.watchPurchases()), hasLength(1));
      expect(await stock(tester), {'leite': 10, 'vela': 2});
    });

    testWidgets('compra antiga não gera pergunta', (tester) async {
      closeFromList(at: DateTime(2026, 12, 20));
      await start(tester, receipt: oneRowReceipt);
      await photoAndReview(tester);
      expect(find.byType(RadioGroup<String>), findsNothing);
    });

    testWidgets('acessibilidade da pergunta com texto grande', (tester) async {
      final handle = tester.ensureSemantics();
      closeFromList();
      await start(tester, receipt: oneRowReceipt, textScale: 2);
      await photoAndReview(tester);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  group('embalagem × unidade da despensa', () {
    String only(String row, String total) =>
        'MERCADO SINTETICO\nCODIGO DESCRICAO|QTDE UN|VL UNIT|VL TOTAL\n'
        '001 7890000000017 $row\nVALOR A PAGAR R\$|$total\n'
        'EMISSAO 26/12/2026 10:00:00';

    testWidgets('2 pacotes de 5 kg somam 10 kg, com a conta editável',
        (tester) async {
      repo.savePantryItem(
          const PantryItem(id: 'arroz', name: 'Arroz', unit: 'kg'),
          isNew: true);
      await start(tester,
          receipt: only('ARROZ TIO JOAO 5KG|2 UN X|25,90|51,80', '51,80'));
      await photoAndReview(tester);
      expect(find.text('Itens (1)'), findsOneWidget);
      await tap(tester, '2 × 5 kg = 10 kg');
      await tester.enterText(find.byKey(const Key('stock-qty')), '9,5');
      await tap(tester, 'Usar');
      expect(find.text('Entram 9,5 kg'), findsOneWidget);

      // Changing the quantity drops the typed amount, now stale.
      await tap(tester, 'ARROZ TIO JOAO 5KG');
      await tester.enterText(find.byKey(const Key('item-qty')), '4');
      await tester.enterText(find.byKey(const Key('item-price')), '12,95');
      await tap(tester, 'Pronto');
      await tap(tester, '4 × 5 kg = 20 kg');
      await tap(tester, 'Cancelar');

      await tap(tester, 'Salvar compra');
      final i = (await now(tester, repo.watchPurchases())).single.items.single;
      expect((i.qty, i.unit, i.totalCents), (20, 'kg', 5180));
      expect((await now(tester, repo.watchPantry())).single.qty, 20);
    });

    testWidgets('sem tamanho: exige a quantidade antes de salvar',
        (tester) async {
      repo.savePantryItem(
          const PantryItem(id: 'arroz', name: 'Arroz', unit: 'kg'),
          isNew: true);
      await start(tester,
          receipt: only('ARROZ TIO JOAO|2 UN X|25,90|51,80', '51,80'));
      await photoAndReview(tester);
      expect(find.text('Confira este item'), findsOneWidget);
      expect(find.text('Está certo'), findsNothing);
      await tap(tester, 'Salvar compra');
      expect(find.textContaining('entra na despensa.'), findsOneWidget);
      expect(await now(tester, repo.watchPurchases()), isEmpty);
      await tap(tester, 'Informar quantidade em kg');
      await tester.enterText(find.byKey(const Key('stock-qty')), '10');
      await tap(tester, 'Usar');
      await tap(tester, 'Salvar compra');
      expect((await now(tester, repo.watchPantry())).single.qty, 10);
    });

    testWidgets('embalagem com 12 pergunta se entram 1 ou 12', (tester) async {
      repo.savePantryItem(const PantryItem(id: 'ovos', name: 'Ovos'),
          isNew: true);
      await start(tester,
          receipt: only('OVOS BRANCOS C/12|1 UN X|10,90|10,90', '10,90'));
      await photoAndReview(tester);
      expect(find.text('1 un'), findsWidgets);
      await tester.tap(find.widgetWithText(OutlinedButton, '12 un'));
      await tester.pumpAndSettle();
      expect(find.text('Itens (1)'), findsOneWidget);
      await tap(tester, 'Salvar compra');
      expect((await now(tester, repo.watchPantry())).single.qty, 12);
    });
  });

  testWidgets('marcados fora do cupom: incluir, desmarcar ou deixar',
      (tester) async {
    repo.savePantryItem(const PantryItem(id: 'vela', name: 'Vela', unit: 'un'),
        isNew: true);
    ListItem ticked(String id, String name, {String? pantry}) => ListItem(
        id: id,
        name: name,
        qty: 2,
        checked: true,
        checkedByName: 'Teste',
        paidCents: 300,
        pantryItemId: pantry,
        createdAt: DateTime(2026));
    repo.addListItems([
      ticked('leite', 'Leite'),
      ticked('vela', 'Vela', pantry: 'vela'),
      ticked('pilha', 'Pilhas'),
      ticked('sal', 'Sal'),
      ListItem(id: 'mel', name: 'Mel', createdAt: DateTime(2026)),
    ]);
    await start(tester, receipt: oneRowReceipt);
    await photoAndReview(tester);
    expect(find.text('Leite · 2 un'), findsNothing);
    expect(find.text('Mel · 1 un'), findsNothing);
    await tap(tester, 'Salvar compra');
    expect(find.textContaining('Diga o que fazer com'), findsOneWidget);
    expect(await now(tester, repo.watchPurchases()), isEmpty);

    // "Para todos", then one exception for each other option.
    await tester.tap(find.text('Deixar marcado').first);
    await tester.pumpAndSettle();
    Future<void> choose(String label, String name) async {
      await tester.tap(find.bySemanticsLabel('$label: $name'));
      await tester.pumpAndSettle();
    }

    await choose('Incluir sem valor', 'Vela');
    await choose('Desmarcar', 'Pilhas');
    await tap(tester, 'Salvar compra');

    final p = (await now(tester, repo.watchPurchases())).single;
    final candle = p.items.last;
    expect((candle.name, candle.qty, candle.totalCents, candle.pantryItemId),
        ('Vela', 2, null, 'vela'));
    expect(p.totalCents, 13000);
    expect((await now(tester, repo.watchPantry())).single.qty, 2);
    final left = {
      for (final l in await now(tester, repo.watchList())) l.name: l.checked,
    };
    expect(left, {'Pilhas': false, 'Sal': true, 'Mel': false});
  });

  testWidgets('marcado em outra medida avisa que não entra na despensa',
      (tester) async {
    repo.savePantryItem(const PantryItem(id: 'sal', name: 'Sal', unit: 'kg'),
        isNew: true);
    repo.addListItems([
      ListItem(
          id: 'l',
          name: 'Sal',
          checked: true,
          pantryItemId: 'sal',
          createdAt: DateTime(2026)),
    ]);
    await start(tester, receipt: oneRowReceipt);
    await photoAndReview(tester);
    await tap(tester, 'Incluir sem valor');
    expect(find.textContaining('Fica só no histórico'), findsOneWidget);
    await tap(tester, 'Salvar compra');
    expect((await now(tester, repo.watchPantry())).single.qty, 0);
    expect(await now(tester, repo.watchList()), isEmpty);
  });

  testWidgets('QR de nota já importada bloqueia', (tester) async {
    repo.closePurchase(Purchase(
      id: syntheticKey(),
      market: 'Sintético',
      at: DateTime(2026, 12, 26),
      items: const [],
      totalCents: 1,
      source: PurchaseSource.receipt,
      byName: '',
      receiptKey: syntheticKey(),
    ));
    await start(tester,
        receipt: oneRowReceipt,
        qr: 'http://www.fazenda.pr.gov.br/nfce/qrcode?p=${syntheticKey()}|3|1');
    await tap(tester, 'Ler QR Code do cupom');
    expect(find.textContaining('já foi salvo em 26/12/2026 (Sintético)'),
        findsOneWidget);
    await tap(tester, 'Ver nota no site oficial');
    expect(opened.single.scheme, 'https');
    expect(opened.single.host, 'www.fazenda.pr.gov.br');

    await photoAndReview(tester);
    final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Salvar compra'));
    expect(button.onPressed, isNull);
  });

  testWidgets('QR fora do governo não oferece abrir', (tester) async {
    await start(tester, qr: 'https://golpe.com/?p=${syntheticKey()}');
    await tap(tester, 'Ler QR Code do cupom');
    expect(find.textContaining('Nota identificada'), findsOneWidget);
    expect(find.text('Ver nota no site oficial'), findsNothing);
  });

  testWidgets('duas fotos, uma ilegível', (tester) async {
    final lines = oneRowReceipt.trim().split('\n');
    await start(tester, photos: [
      'a',
      'x',
      'b'
    ], pages: {
      'a': photoOf(lines.sublist(0, 8).join('\n')),
      'b': photoOf(lines.sublist(6).join('\n')),
    });
    await tap(tester, 'Fotografar cupom');
    await tap(tester, 'Faltou um pedaço? Tirar mais uma');
    expect(find.textContaining('Não consegui ler esta foto'), findsOneWidget);
    await tap(tester, 'Faltou um pedaço? Tirar mais uma');
    await tap(tester, 'Conferir itens');
    expect(find.text('Itens (4)'), findsOneWidget);
    expect(find.textContaining('contadas uma vez só'), findsOneWidget);
  });

  testWidgets('sem OCR (web) avisa e permite digitar', (tester) async {
    await start(tester, supported: false);
    expect(find.text('Fotografar cupom'), findsNothing);
    expect(find.textContaining('só no aplicativo do celular'), findsOneWidget);
    await tap(tester, 'Digitar os itens');
    await tap(tester, 'Adicionar item');
    await tester.enterText(find.byKey(const Key('item-name')), 'Pão');
    await tester.enterText(find.byKey(const Key('item-qty')), '6');
    await tester.enterText(find.byKey(const Key('item-total')), '4,50');
    await tap(tester, 'Pronto');
    await tap(tester, 'Salvar compra');
    expect(find.text('Informe o total do cupom.'), findsOneWidget);
    await tester.tap(find.textContaining('Usar a soma dos itens'));
    await tester.pumpAndSettle();
    await tap(tester, 'Salvar compra');
    final p = (await now(tester, repo.watchPurchases())).single;
    expect(p.totalCents, 450);
    expect(p.receiptKey, isNull);
    expect(p.market, 'Mercado não informado');
  });

  testWidgets('remover item tem desfazer', (tester) async {
    await start(tester, receipt: oneRowReceipt);
    await photoAndReview(tester);
    await tester.tap(find.byTooltip('Remover BANANA CATURRA'));
    await tester.pumpAndSettle();
    expect(find.text('Itens (3)'), findsOneWidget);
    await tap(tester, 'Desfazer');
    expect(find.text('Itens (4)'), findsOneWidget);
  });

  testWidgets('alvos de toque, rótulos e texto grande', (tester) async {
    final handle = tester.ensureSemantics();
    await start(tester,
        receipt: oneRowReceipt.replaceAll('|18,49|18,49', '|18,49|13,49'),
        textScale: 2);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await photoAndReview(tester);
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
