import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../integration_test/main_journey.dart';
import '../widgets/harness.dart' show loadFonts;

/// Same body as integration_test/app_test.dart, on a simulated phone. It does
/// not replace running on Android and iOS: storage and keyboard are fake here.
void main() {
  setUpAll(loadFonts);

  for (final (name, size, scale) in [
    ('360 dp', const Size(360, 740), 1.0),
    ('360 dp, texto 200%', const Size(360, 740), 2.0),
    ('430 dp', const Size(430, 932), 1.0),
  ]) {
    testWidgets('jornada principal em $name', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await mainJourney(t);
    });
  }
}
