import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/planner.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import 'pantry_logic.dart';

/// Everything, or only [item].
Future<void> openMovements(BuildContext context, {PantryItem? item}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MovementsScreen(itemId: item?.id, itemName: item?.name),
      ),
    );

String _two(int n) => n.toString().padLeft(2, '0');

String describeDay(DateTime day, DateTime now) {
  final diff = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  if (diff == 0) return 'Hoje';
  if (diff == 1) return 'Ontem';
  final date = '${_two(day.day)}/${_two(day.month)}';
  return day.year == now.year ? date : '$date/${day.year}';
}

String describeMovement(Movement m, {required String who, String? unit}) {
  final qty = formatQty(m.delta.abs(), unit);
  return switch (m.type) {
    MovementType.withdrawal when m.delta > 0 =>
      '$who devolveu $qty de ${m.itemName}',
    MovementType.withdrawal => '$who retirou $qty de ${m.itemName}',
    MovementType.purchase => '$who comprou $qty de ${m.itemName}',
    MovementType.adjustment =>
      '$who corrigiu a contagem de ${m.itemName}: '
          '${m.delta > 0 ? '+' : '−'}$qty',
  };
}

class MovementsScreen extends ConsumerWidget {
  const MovementsScreen({super.key, this.itemId, this.itemName});
  final String? itemId, itemName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final movements = ref.watch(movementsProvider);
    final all = movements.value;
    return Scaffold(
      appBar: AppBar(
        title: Text(itemName == null ? 'Movimentações' : 'Uso de $itemName'),
      ),
      body: all != null
          ? _list(context, ref, all)
          : movements.hasError
          ? EmptyState(
              icon: Icons.cloud_off_rounded,
              title: 'Não deu para abrir as movimentações',
              message: 'Verifique a internet e tente de novo.',
              action: FilledButton.tonal(
                onPressed: () => ref.invalidate(movementsProvider),
                child: const Text('Tentar de novo'),
              ),
            )
          : const Center(child: CircularProgressIndicator.adaptive()),
    );
  }

  Widget _list(BuildContext context, WidgetRef ref, List<Movement> all) {
    final undone = undoneMovementIds(all);
    final pantry = ref.watch(pantryByIdProvider);
    final myUid = ref.watch(currentUserProvider.select((u) => u.value?.uid));
    final house = ref.watch(houseProvider).value;
    final now = DateTime.now();

    // Day headers (String) and movements, already flat for the builder.
    final rows = <Object>[];
    String? lastDay;
    for (final m in all) {
      if (itemId != null && m.pantryItemId != itemId) continue;
      final day = describeDay(m.at, now);
      if (day != lastDay) rows.add(lastDay = day);
      rows.add(m);
    }
    if (rows.isEmpty) {
      return const EmptyState(
        icon: Icons.history_rounded,
        title: 'Nada por aqui ainda',
        message: 'Retiradas, compras e correções aparecem aqui, com quem fez.',
      );
    }
    final theme = Theme.of(context);
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i];
        if (row is! Movement) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Semantics(
              header: true,
              child: Text('$row', style: theme.textTheme.titleSmall),
            ),
          );
        }
        final item = pantry[row.pantryItemId];
        final isUndone = undone.contains(row.id);
        final author = house?.nameOf(row.byUid, row.byName) ?? row.byName;
        final who = row.byUid == myUid
            ? 'Você'
            : author.isEmpty
            ? 'Alguém'
            : author;
        final text = describeMovement(row, who: who, unit: item?.unit);
        // Purchases are corrected in the history, where the price also lives.
        final canUndo =
            !isUndone &&
            item != null &&
            row.type != MovementType.purchase &&
            !(row.type == MovementType.withdrawal && row.delta > 0);
        return ListTile(
          key: ValueKey(row.id),
          minTileHeight: 64,
          leading: ExcludeSemantics(
            child: CircleAvatar(
              backgroundColor: theme.colorScheme.tertiaryContainer,
              foregroundColor: theme.colorScheme.onTertiaryContainer,
              child: Text(who.characters.first.toUpperCase()),
            ),
          ),
          title: Text(text),
          subtitle: Text(
            '${_two(row.at.hour)}:${_two(row.at.minute)}'
            '${isUndone ? ' · desfeito' : ''}',
          ),
          trailing: canUndo
              ? TextButton(
                  onPressed: () =>
                      PantryActions.of(ref).undoMovement(context, item, row),
                  child: Text('Desfazer', semanticsLabel: 'Desfazer: $text'),
                )
              : null,
        );
      },
    );
  }
}
