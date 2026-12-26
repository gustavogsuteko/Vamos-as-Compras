/// The main journey, shared by the device test (app_test.dart) and by the
/// widget test (test/journeys/main_journey_test.dart). Local mode, no camera,
/// no network.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vamos_as_compras/app.dart';
import 'package:vamos_as_compras/core/format.dart';
import 'package:vamos_as_compras/data/bootstrap.dart';
import 'package:vamos_as_compras/data/local/local_repositories.dart';
import 'package:vamos_as_compras/data/providers.dart';

Future<void> mainJourney(WidgetTester t) async {
  // An animated cursor (iOS) would keep the app from ever settling.
  EditableText.debugDeterministicCursor = true;
  addTearDown(() => EditableText.debugDeterministicCursor = false);
  Intl.defaultLocale = 'pt_BR';
  // Loaded outside the fake clock of widget tests; the bundle caches it.
  await t.runAsync(() => rootBundle.loadString('assets/data/catalogo.json'));
  await _open(t);

  // First opening: empty, and honest about being local.
  await _see(t, find.text('Lista limpinha'));
  expect(find.textContaining('Salvo só neste aparelho'), findsWidgets);

  // Pantry: 2 L of milk at home, warn at 1, goal 4.
  await _tab(t, 'Despensa');
  await _tap(t, find.text('Adicionar item'));
  await _type(t, _field('Produto'), 'Leite');
  await _type(t, _field('Tenho em casa'), '2');
  await _type(t, _field('Avisar com'), '1');
  await _type(t, _field('Meta em casa'), '4');
  await _tap(t, find.text('Salvar'));
  await _see(t, find.textContaining('2 de 4 L', findRichText: true));

  // One tap takes 1 L out, and the product starts running out.
  await _tap(t, find.text('Retirar'));
  await _see(t, find.textContaining('1 de 4 L', findRichText: true));

  // Suggestion -> list: 4 wanted, 1 left, 3 to buy.
  await _tap(t, find.text('Revisar'));
  await _tap(t, find.text('Adicionar 1 item'));
  await _tab(t, 'Lista');
  await _see(t, find.text('3 L'));

  // Several products typed at once.
  await _type(
    t,
    find.byKey(const Key('quick-add-field')),
    '2 detergente, velas, prego',
  );
  await _tap(t, find.text('Adicionar 3'));
  await _see(t, find.text('4 itens para comprar'));
  FocusManager.instance.primaryFocus?.unfocus();
  await _settle(t);

  // At the market: 3 × R$ 4,99; 2 × R$ 2,50; a candle with no price.
  await _tap(t, find.text('Ir às compras'));
  await _check(t, 'Leite', cents: '499');
  await _seeText(t, 'cart-total', formatCents(1497));
  await _check(t, 'Detergente', cents: '250');
  await _check(t, 'Velas');
  await _seeText(t, 'cart-total', formatCents(1997));
  await _seeText(t, 'cart-progress', '3 de 4 · 1 sem preço');

  // Close the trip.
  await _tap(t, find.byKey(const Key('shopping-finish')));
  await _type(t, find.byKey(const Key('checkout-market')), 'Condor');
  await _tap(t, find.byKey(const Key('checkout-save')));

  // What was not bought stays on the list.
  await _see(t, find.text('1 item para comprar'));
  expect(find.text('Prego'), findsOneWidget);
  expect(find.text('Detergente'), findsNothing);

  await _checkResults(t);

  // Closed and opened again, reading what was really written to the device.
  await t.pumpWidget(const SizedBox.shrink());
  await _settle(t);
  await _open(t);
  await _see(t, find.text('1 item para comprar'));
  await _checkResults(t);

  await t.pumpWidget(const SizedBox.shrink());
  await _settle(t);
}

/// Stock went up by what was bought, and the purchase is in the history.
Future<void> _checkResults(WidgetTester t) async {
  await _tab(t, 'Despensa');
  await _see(t, find.textContaining('4 de 4 L', findRichText: true));
  await _see(t, find.text('Detergente'));

  await _tab(t, 'Histórico');
  await _tap(t, find.text('Condor'));
  await _see(t, find.text(formatCents(1997)));
  expect(find.text(formatCents(1497)), findsOneWidget);
  expect(find.text('sem preço'), findsOneWidget);
  await _tap(t, find.byType(BackButton));
  await _tab(t, 'Lista');
}

/// Same start as main.dart, always in local mode.
Future<void> _open(WidgetTester t) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload(); // Drops the cache: only what was saved counts.
  final backend = await bootstrap(config: const FirebaseConfig());
  expect(backend, isA<LocalBackend>());
  await t.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [backendProvider.overrideWithValue(backend)],
      child: const App(),
    ),
  );
  // Lets the preloaded assets reach the app (real time, see above).
  for (var i = 0; i < 3; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump();
  }
  await _settle(t);
}

/// Checks a product in shopping mode and answers the price keypad.
Future<void> _check(WidgetTester t, String name, {String? cents}) async {
  await _tap(t, find.text(name));
  await _see(t, find.byKey(const Key('money-amount')));
  if (cents == null) return _tap(t, find.text('Pular'));
  for (final digit in cents.split('')) {
    // Inside the keypad: the same digit may be elsewhere on the screen.
    await _tap(
      t,
      find
          .descendant(of: find.byType(BottomSheet), matching: find.text(digit))
          .last,
    );
  }
  await _tap(t, find.text('OK'));
}

Future<void> _tab(WidgetTester t, String label) => _tap(
  t,
  find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
);

Finder _field(String label) => find.widgetWithText(TextField, label);

Future<void> _tap(WidgetTester t, Finder finder) async {
  await _see(t, finder);
  await t.ensureVisible(finder);
  await _settle(t);
  await _until(t, () => finder.hitTestable().evaluate().length == 1, finder);
  await t.tap(finder.hitTestable());
  await _settle(t);
}

Future<void> _type(WidgetTester t, Finder finder, String text) async {
  await _see(t, finder);
  await t.ensureVisible(finder);
  await _settle(t);
  await t.enterText(finder, text);
  await _settle(t);
}

Future<void> _see(WidgetTester t, Finder finder) =>
    _until(t, () => finder.evaluate().isNotEmpty, finder);

Future<void> _seeText(WidgetTester t, String key, String text) {
  final finder = find.byKey(Key(key));
  return _until(
    t,
    () => finder.evaluate().isNotEmpty && t.widget<Text>(finder).data == text,
    '"$text" em $key',
  );
}

/// Slow emulators take a while: waits for a result, never for a fixed time.
Future<void> _until(WidgetTester t, bool Function() ok, Object what) async {
  for (var i = 0; i < 150; i++) {
    if (ok()) return;
    await t.pump(const Duration(milliseconds: 100));
  }
  // On CI there is no screen to look at: say what was there instead.
  final visible = [
    for (final e in find.byType(RichText).hitTestable().evaluate())
      (e.widget as RichText).text.toPlainText(),
  ];
  fail('Não apareceu em 15 s: $what\nNa tela: ${visible.join(' | ')}');
}

/// Lets animations finish, without failing if something keeps moving.
Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 30; i++) {
    await t.pump(const Duration(milliseconds: 100));
    if (!t.binding.hasScheduledFrame) return;
  }
}
