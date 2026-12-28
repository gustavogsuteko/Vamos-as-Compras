import 'package:uuid/uuid.dart';

const _uuid = Uuid();
final _namespace = _uuid.v5(Namespace.url.value, 'app:vamos-as-compras');

/// Same closed items -> same id, on any phone and in any order. That is what
/// keeps two phones closing the same shopping trip from saving it twice.
String purchaseIdFor(Iterable<String> listItemIds) {
  final ids = listItemIds.toSet().toList()..sort();
  return _uuid.v5(_namespace, 'purchase:${ids.join('|')}');
}

/// Pantry item created from a list item while closing: also the same on both
/// phones.
String pantryIdFor(String listItemId) =>
    _uuid.v5(_namespace, 'pantry:$listItemId');
