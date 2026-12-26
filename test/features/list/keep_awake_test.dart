import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vamos_as_compras/features/list/keep_awake.dart';

void main() {
  late List<bool> calls;

  Future<NavigatorState> open(WidgetTester t, {SetAwake? set}) async {
    calls = [];
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          setAwakeProvider.overrideWithValue(
            set ?? (on) async => calls.add(on),
          ),
        ],
        child: MaterialApp(navigatorKey: nav, home: const Text('início')),
      ),
    );
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const KeepAwake(child: Scaffold(body: Text('mercado'))),
      ),
    );
    await t.pumpAndSettle();
    return nav.currentState!;
  }

  testWidgets('on while shopping, off after leaving', (t) async {
    final nav = await open(t);
    expect(calls, [true]);
    nav.pop();
    await t.pumpAndSettle();
    expect(calls, [true, false]);
  });

  testWidgets('off under another screen, unchanged under a sheet', (t) async {
    final nav = await open(t);
    showModalBottomSheet<void>(
      context: t.element(find.text('mercado')),
      builder: (_) => const Text('folha'),
    );
    await t.pumpAndSettle();
    expect(calls, [true]);
    nav.pop();
    await t.pumpAndSettle();
    nav.push(MaterialPageRoute<void>(builder: (_) => const Text('fechar')));
    await t.pumpAndSettle();
    expect(calls, [true, false]);
    nav.pop();
    await t.pumpAndSettle();
    expect(calls, [true, false, true]);
  });

  testWidgets('off in background, on again when back', (t) async {
    await open(t);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(calls, [true]);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(calls, [true, false]);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(calls, [true, false, true]);
  });

  testWidgets('a failing plugin does not break the screen', (t) async {
    await open(
      t,
      set: (_) async => throw MissingPluginException('sem suporte'),
    );
    expect(t.takeException(), isNull);
    expect(find.text('mercado'), findsOneWidget);
  });
}
