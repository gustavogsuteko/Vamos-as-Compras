import '../core/models.dart';
import '../core/repositories.dart';

/// [close] releases listeners. Writes already queued keep syncing.
typedef OpenedHouse = ({HouseRepository repository, void Function() close});

/// Where the data lives: Firebase or only this device. Built by `bootstrap()`.
abstract interface class Backend {
  SessionRepository get session;

  /// [user] must have a [AppUser.houseId].
  OpenedHouse openHouse(AppUser user);
}
