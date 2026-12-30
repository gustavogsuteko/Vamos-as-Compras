import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/brands.dart';
import '../../core/catalog.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import '../pantry/pantry_logic.dart';
import 'list_logic.dart';
import 'product_index.dart';
import 'quick_add_parser.dart';
import 'units.dart';

/// Applies [change] to the item as it is now, so that an edit made meanwhile
/// on the other phone is not overwritten.
void editItem(
  WidgetRef ref,
  String id,
  ListItem Function(ListItem now) change,
) {
  final now = ref.read(itemsByIdProvider)[id];
  if (now == null) return;
  ref.read(houseRepositoryProvider).updateListItem(now, change(now));
}

void removeItem(BuildContext context, WidgetRef ref, ListItem item) {
  final repo = ref.read(houseRepositoryProvider)..removeListItems([item.id]);
  showUndo(
    context,
    '${item.name} saiu da lista',
    () => repo.addListItems([item]),
  );
}

/// Asks what was paid for the whole line (or per unit × quantity).
Future<void> askPrice(BuildContext context, WidgetRef ref, String id) async {
  final item = ref.read(itemsByIdProvider)[id];
  if (item == null) return;
  final entry = await showMoneyKeypad(
    context,
    title: item.name,
    initialCents: item.paidCents,
    qty: item.qty,
    unit: item.unit,
    hint: lastPriceHint(item, ref.read(purchasesProvider).value ?? const []),
  );
  if (entry == null || !context.mounted) return;
  editItem(ref, id, (now) => now.copyWith(paidCents: () => entry.cents));
}

enum _SheetAction { price, remove }

/// Details of a line: name, quantity, unit, aisle, price and remove.
Future<void> showItemSheet(
  BuildContext context,
  WidgetRef ref,
  String id,
) async {
  final item = ref.read(itemsByIdProvider)[id];
  if (item == null) return;
  var name = item.name;
  final pantry = ref.read(pantryByIdProvider)[item.pantryItemId];
  final knownBrand = brandToBuy(item, pantry) ?? '';
  var brand = knownBrand;
  final action = await showAppSheet<_SheetAction>(
    context,
    title: item.name,
    builder: (_) => _ItemSheet(
      item,
      brand: knownBrand,
      preferredBrand: pantry?.preferredBrand,
      onName: (v) => name = v.trim(),
      onBrand: (v) => brand = v.trim(),
    ),
  );
  if (!context.mounted) return;
  if (brand != knownBrand) {
    editItem(ref, id, (now) => now.copyWith(brand: brand));
  }
  if (name.isNotEmpty && name != item.name) {
    final link = ref
        .read(productIndexProvider)
        .find(parseEntry('1 $name'))
        ?.pantryItemId;
    editItem(
      ref,
      id,
      (now) => now.copyWith(
        name: name,
        // Another name for the same product, unless it is now the name of
        // something else in the pantry.
        pantryItemId: () => link ?? now.pantryItemId,
      ),
    );
  }
  switch (action) {
    case _SheetAction.price:
      await askPrice(context, ref, id);
    case _SheetAction.remove:
      final now = ref.read(itemsByIdProvider)[id];
      if (now != null) removeItem(context, ref, now);
    case null:
  }
}

class _ItemSheet extends ConsumerStatefulWidget {
  const _ItemSheet(
    this.initial, {
    required this.brand,
    required this.preferredBrand,
    required this.onName,
    required this.onBrand,
  });
  final ListItem initial;
  final String brand;
  final String? preferredBrand;

  /// Saved by the caller when the sheet closes, whichever way it closes.
  final ValueChanged<String> onName, onBrand;

  @override
  ConsumerState<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends ConsumerState<_ItemSheet> {
  /// Price and the quantity it was given for: the line's price follows the
  /// quantity without accumulating rounding.
  late final (int, double)? _priced = widget.initial.paidCents == null
      ? null
      : (widget.initial.paidCents!, widget.initial.qty);

  void _qty(double qty) {
    if (qty <= 0) return Navigator.of(context).pop(_SheetAction.remove);
    final priced = _priced;
    editItem(
      ref,
      widget.initial.id,
      (now) => now.copyWith(
        qty: qty,
        paidCents: priced == null || priced.$2 <= 0
            ? null
            : () => (priced.$1 * qty / priced.$2).round(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.initial.id;
    ref.watch(itemsByIdProvider.select((m) => rowSignature(m[id])));
    final item = ref.read(itemsByIdProvider)[id];
    final text = Theme.of(context).textTheme;
    if (item == null) return const Text('Este item já não está na lista.');
    final by = [
      if (item.addedByName.isNotEmpty) 'Adicionado por ${item.addedByName}',
      if (item.checked && (item.checkedByName ?? '').isNotEmpty)
        'marcado por ${item.checkedByName}',
      item.pantryItemId == null ? 'fora da despensa' : 'ligado à despensa',
    ].join(' · ');
    final paid = item.paidCents;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Text(by, style: text.bodySmall),
        TextFormField(
          initialValue: widget.initial.name,
          decoration: const InputDecoration(labelText: 'Nome'),
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onChanged: widget.onName,
        ),
        TextFormField(
          key: const Key('item-brand'),
          initialValue: widget.brand,
          decoration: InputDecoration(
            labelText: 'Marca',
            helperText: widget.preferredBrand == null
                ? null
                : 'Preferida: ${widget.preferredBrand}. Pegou outra? Troque '
                      'aqui.',
            helperMaxLines: 2,
          ),
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onChanged: widget.onBrand,
        ),
        Center(
          child: QtyStepper(
            key: ValueKey('qty:$id'),
            value: item.qty,
            unit: item.unit,
            itemName: item.name,
            buttonSize: 64,
            onChanged: _qty,
          ),
        ),
        if (paid != null)
          Text(
            '${formatQty(item.qty, item.unit)} por ${formatCents(paid)}',
            textAlign: TextAlign.center,
            style: text.bodyMedium,
          ),
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: units.contains(item.unit) ? item.unit : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Medida'),
                items: [
                  for (final u in units)
                    DropdownMenuItem(value: u, child: Text(u)),
                ],
                onChanged: (u) =>
                    editItem(ref, id, (now) => now.copyWith(unit: u)),
              ),
            ),
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<String>(
                initialValue: categories.containsKey(item.category)
                    ? item.category
                    : 'outros',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Corredor'),
                items: [
                  for (final c in categories.entries)
                    DropdownMenuItem(
                      value: c.key,
                      child: Text(c.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (c) =>
                    editItem(ref, id, (now) => now.copyWith(category: c)),
              ),
            ),
          ],
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).pop(_SheetAction.price),
          icon: const Icon(Icons.payments_outlined),
          label: Text(
            paid == null ? 'Informar o preço pago' : 'Mudar o preço pago',
          ),
        ),
        TextButton.icon(
          onPressed: () => Navigator.of(context).pop(_SheetAction.remove),
          icon: const Icon(Icons.delete_outline_rounded),
          label: const Text('Remover da lista'),
        ),
      ],
    );
  }
}
