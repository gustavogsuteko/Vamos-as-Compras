import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vamos_as_compras/app.dart';
import 'package:vamos_as_compras/core/catalog.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/data/local/local_repositories.dart';
import 'package:vamos_as_compras/data/local/local_store.dart';
import 'package:vamos_as_compras/data/providers.dart';

/// The whole app on the local backend, on a phone-sized screen.
Future<LocalStore> pumpWholeApp(
  WidgetTester tester, {
  List<ListItem> list = const [],
  List<PantryItem> pantry = const [],
  bool askPrice = false,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  SharedPreferences.setMockInitialValues({'prefs.askPrice': askPrice});
  final json = await tester.runAsync(
    () => rootBundle.loadString('assets/data/catalogo.json'),
  );
  final store = (await tester.runAsync(LocalStore.open))!;
  for (final i in list) {
    store.list[i.id] = i;
  }
  for (final p in pantry) {
    store.pantry[p.id] = p;
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        backendProvider.overrideWithValue(LocalBackend(store)),
        catalogProvider.overrideWith((ref) async => Catalog.fromJson(json!)),
      ],
      child: const App(),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

ListItem item(
  String id,
  String name, {
  double qty = 1,
  String unit = 'un',
  bool checked = false,
  int? paid,
  String? pantryId,
}) => ListItem(
  id: id,
  name: name,
  qty: qty,
  unit: unit,
  checked: checked,
  paidCents: paid,
  pantryItemId: pantryId,
  createdAt: DateTime(2026),
);
