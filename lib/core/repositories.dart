import 'models.dart';

/// Failure with a message ready to show to the user, in Portuguese.
class AppFailure implements Exception {
  const AppFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract interface class SessionRepository {
  /// True when data lives only on this device (Firebase not configured).
  bool get isLocalOnly;

  /// Emits null when signed out. Includes the current house id.
  Stream<AppUser?> watchUser();
  Future<void> signIn(String email, String password);
  Future<void> signUp(String name, String email, String password);
  Future<void> resetPassword(String email);
  Future<void> signOut();
  Future<void> createHouse(String name, {String city = 'Curitiba'});

  /// Returns a code valid for 48 hours and for one person. The previous one
  /// stops working.
  Future<String> createInvite();
  Future<void> cancelInvite();
  Future<void> joinHouse(String code);

  /// Whoever created the house may remove anyone else; the open invite is
  /// cancelled too, so that it is not a way back.
  Future<void> removeMember(String uid);

  /// Not possible for the last person: the house would be lost.
  Future<void> leaveHouse();
}

/// Data of one house. Writes are optimistic: they return void, apply locally
/// at once and sync later. Permanent failures are reported on [errors].
abstract interface class HouseRepository {
  Stream<House> watchHouse();
  Stream<List<PantryItem>> watchPantry();
  Stream<List<ListItem>> watchList();

  /// Newest first, without superseded ones (see [Purchase.replacesId]).
  Stream<List<Purchase>> watchPurchases({int limit = 100});
  Stream<List<Movement>> watchMovements({int limit = 500});

  /// True while there are local writes not yet confirmed by the server.
  Stream<bool> watchPendingWrites();
  Stream<AppFailure> get errors;

  String newId();

  /// Creates the item, or updates its details. On update [PantryItem.qty] is
  /// ignored: stock only changes through [movePantry] and [closePurchase].
  void savePantryItem(PantryItem item, {required bool isNew});
  void deletePantryItem(String id);

  /// Atomic: increments stock and records who did it.
  void movePantry(PantryItem item, double delta, MovementType type);

  void addListItems(List<ListItem> items);

  /// Writes only the fields that differ between [before] and [after]. A new
  /// quantity is sent as the difference, so changes on two phones add up.
  void updateListItem(ListItem before, ListItem after);
  void removeListItems(List<String> ids);

  /// One atomic batch: saves the purchase, adds linked items to the pantry
  /// (creating [newPantryItems] first), records movements and removes
  /// [listItemIds] from the list. Calling twice with the same purchase id must
  /// not duplicate anything.
  ///
  /// With [replaces] (its id must equal `purchase.replacesId`), stock moves
  /// only by the difference between the two purchases, per pantry item.
  void closePurchase(
    Purchase purchase, {
    List<String> listItemIds = const [],
    List<PantryItem> newPantryItems = const [],
    Purchase? replaces,
  });

  /// Cancels a purchase: takes its stock back as an adjustment, once even if
  /// both phones do it, and hides it from [watchPurchases]. The same receipt
  /// can be saved again afterwards. List items do not come back by themselves;
  /// to return them to the list, add them with a [newId].
  void voidPurchase(Purchase purchase);
}
