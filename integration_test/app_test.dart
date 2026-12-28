import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'main_journey.dart';

/// On a device or emulator: flutter test integration_test/app_test.dart -d ID
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Separate storage: never touches the data of an installed app.
    SharedPreferences.setPrefix('teste_integracao.');
    await (await SharedPreferences.getInstance()).clear();
  });

  testWidgets(
    'despensa, lista, mercado, histórico e reabertura',
    mainJourney,
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
