/// Domain models shared by every feature. Money is always integer cents.
library;

// Documents may have been written by another version of the app, or outside it.
// One odd field must never stop the whole list from opening, so nothing below
// throws: what cannot be read becomes the default.

/// Limits of [DateTime] are far wider; this keeps screens and sums sane.
final _lastMillis = DateTime.utc(2200).millisecondsSinceEpoch;

DateTime _date(Object? v) => DateTime.fromMillisecondsSinceEpoch(
    v is num && v.isFinite ? v.clamp(0, _lastMillis).toInt() : 0);

/// Next to zero counts as zero: dividing by it would overflow.
double _double(Object? v, [double or = 0]) => v is num && v.isFinite
    ? (v.abs() < 1e-6 ? 0 : v.clamp(-1000000, 1000000).toDouble())
    : or;

int? _cents(Object? v) =>
    v is num && v.isFinite ? v.clamp(-1000000000, 1000000000).toInt() : null;

String? _text(Object? v, [int max = 200]) => v is! String
    ? null
    : v.length > max
    ? v.substring(0, max)
    : v;

/// Null for what could not be the id of a Firestore document.
String? _id(Object? v) =>
    v is String &&
        v.isNotEmpty &&
        v.length <= 200 &&
        !v.contains('/') &&
        v != '.' &&
        v != '..' &&
        !v.startsWith('__')
    ? v
    : null;

/// Only the photo site the app uses. Any other address would let one member
/// make every phone of the house call a server of their choice.
String? _photo(Object? v) {
  final url = v is String ? Uri.tryParse(v) : null;
  return url != null &&
          url.scheme == 'https' &&
          url.host.endsWith('.openfoodfacts.org')
      ? v as String
      : null;
}

class PantryItem {
  const PantryItem({
    required this.id,
    required this.name,
    this.category = 'outros',
    this.unit = 'un',
    this.qty = 0,
    this.minQty = 1,
    this.targetQty = 1,
    this.emoji,
    this.imageUrl,
    this.imageCredit,
    this.brand,
    this.preferredBrand,
  });

  final String id, name, category, unit;

  /// Current stock. Persisted changes go through increments, never overwrites.
  final double qty;

  /// At or below this, the item is suggested for the shopping list.
  final double minQty;

  /// Stock wanted right after the monthly shopping.
  final double targetQty;
  final String? emoji, imageUrl, imageCredit;

  /// What is at home now. More than one brand is separated by commas; see
  /// [brandsOf]. Null = not informed.
  final String? brand;

  /// What the house likes to buy.
  final String? preferredBrand;

  bool get isLow => qty <= minQty;

  PantryItem copyWith({
    String? name,
    String? category,
    String? unit,
    double? qty,
    double? minQty,
    double? targetQty,
    String? emoji,
    String? imageUrl,
    String? imageCredit,
    String? Function()? brand,
  }) =>
      PantryItem(
        id: id,
        name: name ?? this.name,
        category: category ?? this.category,
        unit: unit ?? this.unit,
        qty: qty ?? this.qty,
        minQty: minQty ?? this.minQty,
        targetQty: targetQty ?? this.targetQty,
        emoji: emoji ?? this.emoji,
        imageUrl: imageUrl ?? this.imageUrl,
        imageCredit: imageCredit ?? this.imageCredit,
        brand: brand != null ? brand() : this.brand,
        preferredBrand: preferredBrand,
      );

  Map<String, Object?> toMap() => {
        'name': name,
        'category': category,
        'unit': unit,
        'qty': qty,
        'minQty': minQty,
        'targetQty': targetQty,
        'emoji': emoji,
        'imageUrl': imageUrl,
        'imageCredit': imageCredit,
        if (brand != null) 'brand': brand,
        if (preferredBrand != null) 'preferredBrand': preferredBrand,
      };

  factory PantryItem.fromMap(String id, Map<String, Object?> m) => PantryItem(
        id: id,
        name: _text(m['name']) ?? '',
        category: _text(m['category']) ?? 'outros',
        unit: _text(m['unit']) ?? 'un',
        qty: _double(m['qty']),
        minQty: _double(m['minQty'], 1),
        targetQty: _double(m['targetQty'], 1),
        emoji: _text(m['emoji']),
        imageUrl: _photo(m['imageUrl']),
        imageCredit: _text(m['imageCredit'], 1000),
        brand: _text(m['brand']),
        preferredBrand: _text(m['preferredBrand']),
      );
}

enum MovementType { purchase, withdrawal, adjustment }

class Movement {
  const Movement({
    required this.id,
    required this.pantryItemId,
    required this.itemName,
    required this.delta,
    required this.type,
    required this.byUid,
    required this.byName,
    required this.at,
  });

  final String id, pantryItemId, itemName, byUid, byName;

  /// Negative for withdrawals.
  final double delta;
  final MovementType type;
  final DateTime at;

  Map<String, Object?> toMap() => {
        'pantryItemId': pantryItemId,
        'itemName': itemName,
        'delta': delta,
        'type': type.name,
        'byUid': byUid,
        'byName': byName,
        'at': at.millisecondsSinceEpoch,
      };

  factory Movement.fromMap(String id, Map<String, Object?> m) => Movement(
        id: id,
        pantryItemId: _id(m['pantryItemId']) ?? '',
        itemName: _text(m['itemName']) ?? '',
        delta: _double(m['delta']),
        type: MovementType.values.asNameMap()[m['type']] ??
            MovementType.adjustment,
        byUid: _text(m['byUid']) ?? '',
        byName: _text(m['byName']) ?? '',
        at: _date(m['at']),
      );
}

class ListItem {
  const ListItem({
    required this.id,
    required this.name,
    required this.createdAt,
    this.category = 'outros',
    this.unit = 'un',
    this.qty = 1,
    this.emoji,
    this.imageUrl,
    this.pantryItemId,
    this.addedByName = '',
    this.checked = false,
    this.checkedByName,
    this.paidCents,
    this.brand,
  });

  final String id, name, category, unit, addedByName;
  final double qty;
  final String? emoji, imageUrl, checkedByName;

  /// Null when typed by hand and not (yet) linked to the pantry.
  final String? pantryItemId;
  final bool checked;

  /// TOTAL paid for this line (not the unit price). Null = not informed.
  final int? paidCents;
  final DateTime createdAt;

  /// Brand to buy or in the cart. Null = the preferred one of the pantry item;
  /// empty = whichever, chosen by the person.
  final String? brand;

  /// Nullable fields take a closure so they can be cleared: `paidCents: () => null`.
  ListItem copyWith({
    String? name,
    String? category,
    String? unit,
    double? qty,
    bool? checked,
    String? Function()? checkedByName,
    int? Function()? paidCents,
    String? Function()? pantryItemId,
    String? brand,
  }) =>
      ListItem(
        id: id,
        createdAt: createdAt,
        addedByName: addedByName,
        emoji: emoji,
        imageUrl: imageUrl,
        brand: brand ?? this.brand,
        name: name ?? this.name,
        category: category ?? this.category,
        unit: unit ?? this.unit,
        qty: qty ?? this.qty,
        checked: checked ?? this.checked,
        checkedByName:
            checkedByName != null ? checkedByName() : this.checkedByName,
        paidCents: paidCents != null ? paidCents() : this.paidCents,
        pantryItemId: pantryItemId != null ? pantryItemId() : this.pantryItemId,
      );

  Map<String, Object?> toMap() => {
        'name': name,
        'category': category,
        'unit': unit,
        'qty': qty,
        'emoji': emoji,
        'imageUrl': imageUrl,
        'pantryItemId': pantryItemId,
        'addedByName': addedByName,
        'checked': checked,
        'checkedByName': checkedByName,
        'paidCents': paidCents,
        if (brand != null) 'brand': brand,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  factory ListItem.fromMap(String id, Map<String, Object?> m) => ListItem(
        id: id,
        name: _text(m['name']) ?? '',
        category: _text(m['category']) ?? 'outros',
        unit: _text(m['unit']) ?? 'un',
        qty: _double(m['qty'], 1),
        emoji: _text(m['emoji']),
        imageUrl: _photo(m['imageUrl']),
        pantryItemId: _id(m['pantryItemId']),
        addedByName: _text(m['addedByName']) ?? '',
        checked: m['checked'] == true,
        checkedByName: _text(m['checkedByName']),
        paidCents: _cents(m['paidCents']),
        brand: _text(m['brand']),
        createdAt: _date(m['createdAt']),
      );
}

class PurchaseItem {
  const PurchaseItem({
    required this.name,
    required this.qty,
    required this.unit,
    this.category = 'outros',
    this.totalCents,
    this.pantryItemId,
    this.brand,
  });

  final String name, unit, category;
  final double qty;

  /// Total of the line. Null = not informed, and must stay out of averages.
  final int? totalCents;
  final String? pantryItemId, brand;

  int? get unitCents {
    if (totalCents == null || qty <= 0) return null;
    final price = totalCents! / qty;
    return price.isFinite ? price.round() : null;
  }

  Map<String, Object?> toMap() => {
        'name': name,
        'qty': qty,
        'unit': unit,
        'category': category,
        'totalCents': totalCents,
        'pantryItemId': pantryItemId,
        if (brand != null) 'brand': brand,
      };

  factory PurchaseItem.fromMap(Map<String, Object?> m) => PurchaseItem(
        name: _text(m['name']) ?? '',
        qty: _double(m['qty'], 1),
        unit: _text(m['unit']) ?? 'un',
        category: _text(m['category']) ?? 'outros',
        totalCents: _cents(m['totalCents']),
        pantryItemId: _id(m['pantryItemId']),
        brand: _text(m['brand']),
      );
}

enum PurchaseSource { list, receipt }

class Purchase {
  const Purchase({
    required this.id,
    required this.market,
    required this.at,
    required this.items,
    required this.totalCents,
    required this.source,
    required this.byName,
    this.byUid,
    this.receiptKey,
    this.replacesId,
  });

  final String id, market, byName;

  /// Account that saved it. Null in purchases of the first version.
  final String? byUid;
  final DateTime at;
  final List<PurchaseItem> items;

  /// Amount actually paid (may differ from the items' sum due to discounts).
  final int totalCents;
  final PurchaseSource source;

  /// 44-digit NFC-e access key, when known. Prevents importing twice.
  final String? receiptKey;

  /// Id of the purchase this one supersedes (a receipt read after the same
  /// shopping was closed from the list). Superseded purchases stay stored but
  /// are never returned by `watchPurchases`, so spending counts once.
  final String? replacesId;

  Map<String, Object?> toMap() => {
        'market': market,
        'byName': byName,
        if (byUid != null) 'byUid': byUid,
        'at': at.millisecondsSinceEpoch,
        'items': [for (final i in items) i.toMap()],
        'totalCents': totalCents,
        'source': source.name,
        'receiptKey': receiptKey,
        'replacesId': replacesId,
      };

  factory Purchase.fromMap(String id, Map<String, Object?> m) => Purchase(
        id: id,
        market: _text(m['market']) ?? '',
        byName: _text(m['byName']) ?? '',
        byUid: _text(m['byUid']),
        at: _date(m['at']),
        items: [
          if (m['items'] case final List<Object?> lines)
            for (final line in lines.whereType<Map<Object?, Object?>>())
              PurchaseItem.fromMap({
                for (final MapEntry(:key, :value) in line.entries)
                  if (key is String) key: value,
              }),
        ],
        totalCents: _cents(m['totalCents']) ?? 0,
        source: PurchaseSource.values.asNameMap()[m['source']] ??
            PurchaseSource.list,
        receiptKey: _text(m['receiptKey']),
        replacesId: _text(m['replacesId'], 1000),
      );
}

class House {
  const House({
    required this.id,
    required this.name,
    required this.members,
    this.city = 'Curitiba',
    this.ownerId,
    this.inviteCode,
    this.inviteUntil,
  });

  final String id, name, city;

  /// Who created the house, or the oldest member after they left. Only this
  /// person removes others.
  final String? ownerId;

  /// The open invite, if any: one at a time, good for one person.
  final String? inviteCode;
  final DateTime? inviteUntil;

  bool hasOpenInvite(DateTime now) =>
      inviteCode != null && (inviteUntil?.isAfter(now) ?? false);

  /// The name the house knows for [uid]; [written] is what the record itself
  /// claims, used only when that account is no longer here.
  String nameOf(String? uid, String written) => members[uid] ?? written;

  /// uid -> display name.
  final Map<String, String> members;
}

class AppUser {
  const AppUser({required this.uid, required this.name, this.houseId});
  final String uid, name;
  final String? houseId;
}
