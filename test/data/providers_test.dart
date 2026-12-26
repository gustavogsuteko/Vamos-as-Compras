import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vamos_as_compras/core/repositories.dart';
import 'package:vamos_as_compras/data/bootstrap.dart';
import 'package:vamos_as_compras/data/providers.dart';

import 'fixtures.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('sem Firebase, bootstrap entrega o modo local pronto para uso', () async {
    final backend = await bootstrap(config: const FirebaseConfig());
    final container = ProviderContainer.test(
      overrides: [backendProvider.overrideWithValue(backend)],
    );
    expect(container.read(sessionRepositoryProvider).isLocalOnly, isTrue);
    container.listen(currentUserProvider, (_, _) {});
    await container.read(currentUserProvider.future);
    container.listen(pantryProvider, (_, _) {});
    container.read(houseRepositoryProvider).savePantryItem(rice, isNew: true);
    await pumpEventQueue();
    expect(container.read(pantryProvider).value?.single.name, 'Arroz');
    expect(container.read(houseRepositoryProvider),
        same(container.read(houseRepositoryProvider)));
  });

  test('configuração pela metade falha em vez de cair no modo local', () async {
    await expectLater(
      bootstrap(config: const FirebaseConfig(apiKey: 'x', projectId: 'y')),
      throwsA(isA<AppFailure>().having((f) => f.message, 'message',
          contains('FIREBASE_MESSAGING_SENDER_ID'))),
    );
  });
}
