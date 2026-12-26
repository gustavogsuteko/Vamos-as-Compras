/// Domain models shared by every feature. Money is always integer cents.
library;

DateTime _date(Object? v) =>
    DateTime.fromMillisecondsSinceEpoch((v as num?)?.toInt() ?? 0);
double _double(Object? v, [double or = 0]) => (v as num?)?.toDouble() ?? or;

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
  });

  final String id, name, category, unit;

  /// Current stock. Persisted changes go through increments, never overwrites.
  final double qty;

  /// At or below this, the item is suggested for the shopping list.
  final double minQty;

  /// Stock wanted right after the monthly shopping.
  final double targetQty;
  final String? emoji, imageUrl, imageCredit;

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
      };

  factory PantryItem.fromMap(String id, Map<String, Object?> m) => PantryItem(
        id: id,
        name: m['name'] as String? ?? '',
        category: m['category'] as String? ?? 'outros',
        unit: m['unit'] as String? ?? 'un',
        qty: _double(m['qty']),
        minQty: _double(m['minQty'], 1),
        targetQty: _double(m['targetQty'], 1),
        emoji: m['emoji'] as String?,
        imageUrl: m['imageUrl'] as String?,
        imageCredit: m['imageCredit'] as String?,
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
        pantryItemId: m['pantryItemId'] as String? ?? '',
        itemName: m['itemName'] as String? ?? '',
        delta: _double(m['delta']),
        type: MovementType.values.asNameMap()[m['type']] ??
            MovementType.adjustment,
        byUid: m['byUid'] as String? ?? '',
        byName: m['byName'] as String? ?? '',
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
  }) =>
      ListItem(
        id: id,
        createdAt: createdAt,
        addedByName: addedByName,
        emoji: emoji,
        imageUrl: imageUrl,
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
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  factory ListItem.fromMap(String id, Map<String, Object?> m) => ListItem(
        id: id,
        name: m['name'] as String? ?? '',
        category: m['category'] as String? ?? 'outros',
        unit: m['unit'] as String? ?? 'un',
        qty: _double(m['qty'], 1),
        emoji: m['emoji'] as String?,
        imageUrl: m['imageUrl'] as String?,
        pantryItemId: m['pantryItemId'] as String?,
        addedByName: m['addedByName'] as String? ?? '',
        checked: m['checked'] as bool? ?? false,
        checkedByName: m['checkedByName'] as String?,
        paidCents: (m['paidCents'] as num?)?.toInt(),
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
  });

  final String name, unit, category;
  final double qty;

  /// Total of the line. Null = not informed, and must stay out of averages.
  final int? totalCents;
  final String? pantryItemId;

  int? get unitCents =>
      totalCents == null || qty <= 0 ? null : (totalCents! / qty).round();

  Map<String, Object?> toMap() => {
        'name': name,
        'qty': qty,
        'unit': unit,
        'category': category,
        'totalCents': totalCents,
        'pantryItemId': pantryItemId,
      };

  factory PurchaseItem.fromMap(Map<String, Object?> m) => PurchaseItem(
        name: m['name'] as String? ?? '',
        qty: _double(m['qty'], 1),
        unit: m['unit'] as String? ?? 'un',
        category: m['category'] as String? ?? 'outros',
        totalCents: (m['totalCents'] as num?)?.toInt(),
        pantryItemId: m['pantryItemId'] as String?,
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
    this.receiptKey,
    this.replacesId,
  });

  final String id, market, byName;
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
        'at': at.millisecondsSinceEpoch,
        'items': [for (final i in items) i.toMap()],
        'totalCents': totalCents,
        'source': source.name,
        'receiptKey': receiptKey,
        'replacesId': replacesId,
      };

  factory Purchase.fromMap(String id, Map<String, Object?> m) => Purchase(
        id: id,
        market: m['market'] as String? ?? '',
        byName: m['byName'] as String? ?? '',
        at: _date(m['at']),
        items: [
          for (final i in (m['items'] as List? ?? const []))
            PurchaseItem.fromMap(Map<String, Object?>.from(i as Map)),
        ],
        totalCents: (m['totalCents'] as num?)?.toInt() ?? 0,
        source: PurchaseSource.values.asNameMap()[m['source']] ??
            PurchaseSource.list,
        receiptKey: m['receiptKey'] as String?,
        replacesId: m['replacesId'] as String?,
      );
}

class House {
  const House({
    required this.id,
    required this.name,
    required this.members,
    this.city = 'Curitiba',
  });

  final String id, name, city;

  /// uid -> display name.
  final Map<String, String> members;
}

class AppUser {
  const AppUser({required this.uid, required this.name, this.houseId});
  final String uid, name;
  final String? houseId;
}
