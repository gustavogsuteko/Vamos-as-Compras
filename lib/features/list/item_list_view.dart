import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import 'list_logic.dart';

/// Lazy list with stable keys: rows keep their state when others come and go.
class ItemListView extends StatelessWidget {
  const ItemListView({
    super.key,
    required this.layout,
    required this.itemBuilder,
  });

  final ListLayout layout;

  /// The widget must have the key `ValueKey('i:$id')`.
  final Widget Function(String id) itemBuilder;

  @override
  Widget build(BuildContext context) => ListView.builder(
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    padding: const EdgeInsets.only(bottom: 24),
    itemCount: layout.rows.length,
    findChildIndexCallback: (key) => layout.positions[(key as ValueKey).value],
    itemBuilder: (context, i) => switch (layout.rows[i]) {
      HeaderRow(category: null, :final count) => Padding(
        key: ValueKey(layout.rows[i].key),
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
        child: Semantics(
          header: true,
          child: Text(
            'No carrinho · ${itemsLabel(count)}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
      HeaderRow(:final category, :final count) => CategoryHeader(
        key: ValueKey(layout.rows[i].key),
        category: category!,
        trailing: itemsLabel(count),
      ),
      ItemRow(:final id) => itemBuilder(id),
    },
  );
}

/// Checks or unchecks, recording who did it.
void toggleItem(WidgetRef ref, String id) {
  final item = ref.read(itemsByIdProvider)[id];
  if (item == null) return;
  final me = ref.read(currentUserProvider).value?.name;
  HapticFeedback.lightImpact();
  ref
      .read(houseRepositoryProvider)
      .updateListItem(
        item,
        item.copyWith(
          checked: !item.checked,
          checkedByName: () => item.checked ? null : me,
        ),
      );
}
