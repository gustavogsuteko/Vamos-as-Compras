import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/repositories.dart';
import 'backend.dart';

/// Must be overridden with the result of `bootstrap()`:
/// `ProviderScope(overrides: [backendProvider.overrideWithValue(backend)])`.
final backendProvider = Provider<Backend>(
  (ref) => throw StateError('Sobrescreva backendProvider com bootstrap().'),
);

final sessionRepositoryProvider = Provider<SessionRepository>(
  (ref) => ref.watch(backendProvider).session,
);

/// Null when signed out. `houseId` is null until a house is created or joined.
final currentUserProvider = StreamProvider<AppUser?>(
  (ref) => ref.watch(sessionRepositoryProvider).watchUser(),
);

/// Only valid with a signed-in user who has a house: screens that use it (or
/// any provider below) must come after that check. Throws StateError otherwise.
final houseRepositoryProvider = Provider<HouseRepository>((ref) {
  // Compared by value, so unrelated user updates do not reopen the house.
  final (uid, name, houseId) = ref.watch(currentUserProvider.select((user) {
    final u = user.value;
    return (u?.uid, u?.name, u?.houseId);
  }));
  if (uid == null || houseId == null) {
    throw StateError('Nenhuma casa aberta.');
  }
  final opened = ref
      .watch(backendProvider)
      .openHouse(AppUser(uid: uid, name: name ?? '', houseId: houseId));
  ref.onDispose(opened.close);
  return opened.repository;
});

final houseProvider = StreamProvider<House>(
  (ref) => ref.watch(houseRepositoryProvider).watchHouse(),
);

final pantryProvider = StreamProvider<List<PantryItem>>(
  (ref) => ref.watch(houseRepositoryProvider).watchPantry(),
);

final listProvider = StreamProvider<List<ListItem>>(
  (ref) => ref.watch(houseRepositoryProvider).watchList(),
);

final purchasesProvider = StreamProvider<List<Purchase>>(
  (ref) => ref.watch(houseRepositoryProvider).watchPurchases(),
);

final movementsProvider = StreamProvider<List<Movement>>(
  (ref) => ref.watch(houseRepositoryProvider).watchMovements(),
);

final pendingWritesProvider = StreamProvider<bool>(
  (ref) => ref.watch(houseRepositoryProvider).watchPendingWrites(),
);

/// Use with `ref.listen` near the root to show a message.
final errorsProvider = StreamProvider<AppFailure>(
  (ref) => ref.watch(houseRepositoryProvider).errors,
);
