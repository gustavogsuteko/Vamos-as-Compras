import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/providers.dart';
import 'package:vamos_as_compras/theme/app_theme.dart';
import 'package:vamos_as_compras/widgets/widgets.dart';

import 'harness.dart';

class _Session extends Fake implements SessionRepository {
  _Session(this.isLocalOnly);
  @override
  final bool isLocalOnly;
}

void main() {
  setUpAll(loadFonts);

  final gallery = ListView(
    children: [
      const CategoryHeader(
        category: 'frios',
        trailing: '12 itens · R\$ 187,40',
      ),
      const Row(
        children: [
          ProductAvatar(name: 'Leite', emoji: '🥛'),
          ProductAvatar(name: 'água sanitária'),
          ProductAvatar(name: ''),
        ],
      ),
      QtyStepper(value: 1.25, unit: 'kg', itemName: 'carne', onChanged: (_) {}),
      SizedBox(
        height: 500,
        child: EmptyState(
          icon: Icons.shopping_basket_rounded,
          title: 'Lista limpinha',
          message: 'O que está faltando em casa?',
          action: FilledButton(
            onPressed: () {},
            child: const Text('Ver o que falta na despensa'),
          ),
        ),
      ),
    ],
  );

  for (final dark in [false, true]) {
    testWidgets('alvos, nomes e contraste (${dark ? 'escuro' : 'claro'})', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, gallery, dark: dark);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  }

  testWidgets('texto a 200% em tela estreita não estoura', (tester) async {
    await pumpApp(tester, gallery, textScale: 2, size: const Size(320, 640));
    expect(tester.takeException(), isNull);
  });

  testWidgets('CategoryHeader encosta o complemento na margem direita', (
    tester,
  ) async {
    await pumpApp(
      tester,
      const CategoryHeader(category: 'limpeza', trailing: '2 itens'),
    );
    expect(tester.getRect(find.text('2 itens')).right, 344);
  });

  testWidgets('ProductAvatar mantém o tamanho com foto que falha', (
    tester,
  ) async {
    await pumpApp(
      tester,
      const Center(
        child: ProductAvatar(
          name: 'Café',
          emoji: '☕',
          imageUrl: 'https://x.test/a.png',
        ),
      ),
    );
    expect(tester.getSize(find.byType(ProductAvatar)), const Size(44, 44));
    expect(find.text('☕'), findsOneWidget);
  });

  group('QtyStepper', () {
    testWidgets('toques rápidos contam mesmo sem o pai atualizar', (
      tester,
    ) async {
      final calls = <double>[];
      await pumpApp(
        tester,
        Center(
          child: QtyStepper(value: 1, unit: 'un', onChanged: calls.add),
        ),
      );
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byIcon(Icons.add_rounded));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(calls, [2, 3, 4]);
      expect(find.text('4 un'), findsOneWidget);
      // The parent never accepted the change, so its value wins in the end.
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('1 un'), findsOneWidget);
    });

    testWidgets('respeita mínimo e passo da unidade', (tester) async {
      final calls = <double>[];
      await pumpApp(
        tester,
        Center(
          child: QtyStepper(value: .3, unit: 'kg', onChanged: calls.add),
        ),
      );
      await tester.tap(find.byIcon(Icons.remove_rounded));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.remove_rounded));
      await tester.tap(find.byIcon(Icons.add_rounded));
      expect(calls, [0, .5]);
    });

    testWidgets('digitar quantidade exata', (tester) async {
      final calls = <double>[];
      await pumpApp(
        tester,
        Center(
          child: QtyStepper(value: 1, unit: 'kg', onChanged: calls.add),
        ),
      );
      await tester.tap(find.text('1 kg'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), ',');
      await tester.tap(find.text('OK'));
      await tester.pump();
      expect(find.text('Digite um número, como 1,5'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '0,755');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(calls, [.755]);
    });
  });

  group('teclado de dinheiro', () {
    late Future<MoneyEntry?> answer;

    Future<void> open(
      WidgetTester tester, {
      int? initial,
      double qty = 1,
      String unit = 'un',
      double scale = 1,
      Size size = const Size(360, 740),
    }) async {
      await pumpApp(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => answer = showMoneyKeypad(
              context,
              title: 'Leite integral',
              initialCents: initial,
              qty: qty,
              unit: unit,
            ),
            child: const Text('abrir'),
          ),
        ),
        textScale: scale,
        size: size,
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    Future<void> tapKeys(WidgetTester tester, List<String> keys) async {
      for (final k in keys) {
        await tester.tap(
          k == '<' ? find.byIcon(Icons.backspace_outlined) : find.text(k),
        );
        await tester.pump();
      }
    }

    String shown(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const Key('money-amount')))
        .data!
        .replaceAll('\u00a0', ' ');

    testWidgets('digita em centavos, com 00 e apagar', (tester) async {
      await open(tester);
      await tapKeys(tester, ['1', '2', '9', '9']);
      expect(shown(tester), 'R\$ 12,99');
      await tapKeys(tester, ['<', '<', '00']);
      expect(shown(tester), 'R\$ 12,00');
      expect(tester.testTextInput.isVisible, isFalse);
      await tapKeys(tester, ['OK']);
      expect((await answer)!.cents, 1200);
    });

    testWidgets('primeiro dígito substitui o preço anterior', (tester) async {
      await open(tester, initial: 459);
      expect(shown(tester), 'R\$ 4,59');
      await tapKeys(tester, ['5', '00', 'OK']);
      expect((await answer)!.cents, 500);
    });

    testWidgets('limpar, pular, fechar e OK sem mudança', (tester) async {
      await open(tester, initial: 459);
      await tapKeys(tester, ['Limpar preço']);
      final cleared = await answer;
      expect(cleared, isNotNull);
      expect(cleared!.cents, isNull);

      await open(tester, initial: 459);
      await tester.tap(find.byTooltip('Fechar'));
      expect(await answer, isNull);
      await tester.pumpAndSettle();

      await open(tester, initial: 459);
      await tapKeys(tester, ['OK']);
      expect(await answer, isNull);

      await open(tester);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'OK'))
            .onPressed,
        isNull,
      );
      await tapKeys(tester, ['Pular']);
      expect(await answer, isNull);
    });

    testWidgets('não passa do limite', (tester) async {
      await open(tester);
      await tapKeys(tester, List.filled(12, '9'));
      expect(shown(tester), 'R\$ 999.999,99');
    });

    testWidgets('preço unitário vira total da linha', (tester) async {
      await open(tester, qty: 3);
      await tapKeys(tester, ['4', '9', '9']);
      expect(
        find.textContaining(RegExp(r'3 un × R\$\s4,99 = R\$\s14,97')),
        findsOneWidget,
      );
      await tapKeys(tester, ['OK']);
      expect((await answer)!.cents, 1497);

      await open(tester, qty: .755, unit: 'kg');
      await tapKeys(tester, ['1', '9', '9', '0', 'OK']);
      expect((await answer)!.cents, 1502);

      await open(tester, qty: 3);
      await tapKeys(tester, ['total', '1', '0', '00', 'OK']);
      expect((await answer)!.cents, 1000);
    });

    testWidgets('trocar para "cada" não altera o preço que já existia', (
      tester,
    ) async {
      await open(tester, initial: 1000, qty: 3);
      await tapKeys(tester, ['cada']);
      expect(shown(tester), 'R\$ 3,33');
      await tapKeys(tester, ['OK']);
      expect(await answer, isNull);
    });

    testWidgets('teclado físico', (tester) async {
      await open(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit7, character: '7');
      await tester.sendKeyEvent(LogicalKeyboardKey.digit5, character: '5');
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0, character: '0');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect((await answer)!.cents, 70);
    });

    testWidgets('teclas de 64 dp e acessíveis', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      for (final k in ['1', '5', '00', '0']) {
        final size = tester.getSize(
          find.ancestor(of: find.text(k), matching: find.byType(InkWell)).first,
        );
        expect(size.height, greaterThanOrEqualTo(64));
        expect(size.width, greaterThanOrEqualTo(64));
      }
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });

    testWidgets('200% em celular comum: todas as teclas sem rolar', (
      tester,
    ) async {
      await open(tester, scale: 2, size: const Size(390, 800), qty: 3);
      await tapKeys(tester, ['4', '9', '9', 'OK']);
      expect((await answer)!.cents, 1497);
    });

    for (final size in [const Size(320, 568), const Size(740, 360)]) {
      testWidgets('200% em ${size.width}x${size.height}: OK sempre visível', (
        tester,
      ) async {
        await open(
          tester,
          scale: 2,
          size: size,
          initial: 99999999,
          qty: 1.5,
          unit: 'kg',
        );
        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(find.widgetWithText(FilledButton, 'OK')).bottom,
          lessThanOrEqualTo(size.height),
        );
        await tapKeys(tester, ['OK']);
        expect(await answer, isNull);
      });
    }
  });

  testWidgets('showUndo substitui a anterior, desfaz e some em 6 s', (
    tester,
  ) async {
    var undone = 0;
    await pumpApp(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showUndo(context, 'Leite removido', () => undone++),
          child: const Text('x'),
        ),
      ),
    );
    await tester.tap(find.text('x'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('x'));
    await tester.pumpAndSettle();
    expect(find.text('Leite removido'), findsOneWidget);
    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    await tester.tap(find.text('x'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.text('Leite removido'), findsNothing);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('showUndo com nome comprido mantém Desfazer na tela ($scale)', (
      tester,
    ) async {
      var undone = 0;
      await pumpApp(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showUndo(context, 'palavra ' * 60, () => undone++),
            child: const Text('x'),
          ),
        ),
        textScale: scale,
        size: const Size(320, 568),
      );
      await tester.tap(find.text('x'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final action = tester.getRect(find.text('Desfazer'));
      expect(action.top, greaterThan(0));
      expect(action.bottom, lessThan(568));
      expect(action.right, lessThan(320));
      await tester.tap(find.text('Desfazer'));
      expect(undone, 1);
    });
  }

  testWidgets('showAppSheet sem animação quando o sistema pede', (
    tester,
  ) async {
    late BuildContext ctx;
    await pumpApp(
      tester,
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    unawaited(
      showAppSheet<void>(
        ctx,
        title: 'Folha',
        builder: (_) =>
            Column(children: List.generate(40, (i) => Text('linha $i'))),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(find.text('Folha')).top, lessThan(740));
    expect(tester.takeException(), isNull);
  });

  group('SyncBanner', () {
    Future<(StreamController<bool>, StreamController<AppFailure>)> pump(
      WidgetTester tester, {
      bool local = false,
    }) async {
      final pending = StreamController<bool>();
      final errors = StreamController<AppFailure>();
      addTearDown(pending.close);
      addTearDown(errors.close);
      await pumpApp(
        tester,
        ProviderScope(
          overrides: [
            sessionRepositoryProvider.overrideWithValue(_Session(local)),
            pendingWritesProvider.overrideWith((ref) => pending.stream),
            errorsProvider.overrideWith((ref) => errors.stream),
          ],
          child: const Column(children: [SyncBanner()]),
        ),
        textScale: 2,
      );
      return (pending, errors);
    }

    testWidgets('modo local avisa', (tester) async {
      await pump(tester, local: true);
      expect(find.textContaining('Salvo só neste aparelho'), findsOneWidget);
    });

    testWidgets('silêncio, espera após 2 s, sincronizado e silêncio', (
      tester,
    ) async {
      final (pending, _) = await pump(tester);
      pending.add(true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Text), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(find.textContaining('Aguardando internet'), findsOneWidget);
      pending.add(false);
      await tester.pump();
      await tester.pump();
      expect(find.text('Tudo sincronizado'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.byType(Text), findsNothing);
      expect(tester.getSize(find.byType(SyncBanner)).height, 0);
    });

    testWidgets('erro aparece e pode ser fechado', (tester) async {
      final (_, errors) = await pump(tester);
      errors.add(const AppFailure('Não foi salvo.'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('Não foi salvo.'), findsOneWidget);
      await tester.tap(find.byTooltip('Fechar aviso'));
      await tester.pumpAndSettle();
      expect(find.text('Não foi salvo.'), findsNothing);
    });
  });

  test('temas têm AppColors', () {
    expect(AppTheme.light().extension<AppColors>(), AppColors.light);
    expect(AppTheme.dark().extension<AppColors>(), AppColors.dark);
  });
}
