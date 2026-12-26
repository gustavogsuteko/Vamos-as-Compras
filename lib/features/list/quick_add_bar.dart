import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import 'item_sheet.dart';
import 'list_logic.dart';
import 'product_index.dart';
import 'quick_add_parser.dart';
import 'quick_adder.dart';

/// Always-visible field to add products. Adding never closes the keyboard and
/// never waits for the network.
///
/// Put it in `Scaffold.bottomNavigationBar`: it moves itself above the
/// keyboard, and messages appear above it.
class QuickAddBar extends ConsumerStatefulWidget {
  const QuickAddBar({super.key, this.above});

  /// Shown over the field while it is not in use.
  final Widget? above;

  @override
  ConsumerState<QuickAddBar> createState() => _QuickAddBarState();
}

class _QuickAddBarState extends ConsumerState<QuickAddBar> {
  final _text = TextEditingController();
  final _focus = FocusNode(debugLabel: 'Adicionar produto');
  final _chips = ScrollController();

  /// Just added: its − ＋ stays at hand for a few seconds.
  String? _lastId;
  Timer? _lastTimer;
  String _seen = '';

  @override
  void initState() {
    super.initState();
    // Loads the catalog before the first key, so that not even the first
    // product goes to the wrong aisle.
    ref.listenManual(productIndexProvider, (_, _) {});
    _focus.addListener(() => setState(() {}));
    _text.addListener(_textChanged);
  }

  @override
  void dispose() {
    _lastTimer?.cancel();
    _text.dispose();
    _focus.dispose();
    _chips.dispose();
    super.dispose();
  }

  void _textChanged() {
    if (_text.text == _seen) return; // Only the cursor moved.
    _seen = _text.text;
    if (_chips.hasClients) _chips.jumpTo(0);
    setState(() {
      if (_seen.isNotEmpty) _lastId = null;
    });
  }

  void _keepLast() {
    _lastTimer?.cancel();
    _lastTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _lastId = null);
    });
  }

  void _done(AddResult? result) {
    if (result == null) return;
    HapticFeedback.selectionClick();
    _text.clear();
    setState(() => _lastId = result.lastId);
    _keepLast();
    final adder = ref.read(quickAdderProvider);
    showUndo(context, result.message, () => adder.undo(result));
  }

  void _submit() {
    // Enter on an empty field: nothing left to add, so the keyboard may go.
    if (_text.text.trim().isEmpty) return _focus.unfocus();
    _done(ref.read(quickAdderProvider).addText(_text.text));
  }

  /// Also adds the items typed before the one being completed.
  void _pick(KnownProduct product) {
    final pieces = splitEntries(_text.text);
    final typed = parseEntry(pieces.last);
    _done(
      ref.read(quickAdderProvider).addEntries([
        ...parseQuickAdd(pieces.take(pieces.length - 1).join('\n')),
        typed?.copyWith(name: product.name) ?? ParsedEntry(name: product.name),
      ]),
    );
  }

  List<Widget> _suggestions(ProductIndex index) {
    // Joined because sets do not compare by value.
    final onList = ref.watch(
      listProvider.select(
        (l) => [
          for (final i in l.value ?? const [])
            if (!i.checked) nameKey(i.name),
        ].join('\n'),
      ),
    );
    final keys = onList.split('\n').toSet();
    final query = parseEntry(splitEntries(_text.text).last);
    final products = query == null
        ? index.frequent(except: keys)
        : index.search(query.name);
    final exact =
        query != null &&
        products.any((p) => p.keys.contains(nameKey(query.name)));
    return [
      if (_lastId != null && _text.text.isEmpty)
        _LastAdded(
          key: ValueKey('last:$_lastId'),
          id: _lastId!,
          onUse: _keepLast,
        ),
      for (final p in products)
        ActionChip(
          key: ValueKey('chip:${p.key}'),
          avatar: keys.contains(p.key)
              ? const Icon(Icons.check_rounded, size: 18)
              : p.emoji == null
              ? const Icon(Icons.shopping_basket_outlined, size: 18)
              : Text(p.emoji!, textScaler: TextScaler.noScaling),
          label: Text(p.name),
          tooltip: keys.contains(p.key)
              ? '${p.name} já está na lista: somar'
              : 'Adicionar ${p.name}',
          materialTapTargetSize: MaterialTapTargetSize.padded,
          onPressed: () => _pick(p),
        ),
      if (query != null && !exact)
        ActionChip(
          key: const ValueKey('chip:create'),
          avatar: const Icon(Icons.add_rounded, size: 18),
          label: Text('Criar “${query.name}”'),
          onPressed: _submit,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final count = parseQuickAdd(_text.text).length;
    final open = _focus.hasFocus || _text.text.isNotEmpty || _lastId != null;
    final chips = open
        ? _suggestions(ref.watch(productIndexProvider))
        : const <Widget>[];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        color: colors.surfaceContainer,
        child: SafeArea(
          top: false,
          child: TextFieldTapRegion(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.above != null && !open) widget.above!,
                if (chips.isNotEmpty)
                  SingleChildScrollView(
                    controller: _chips,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: Row(spacing: 8, children: chips),
                  ),
                Padding(
                  // Keeps the field's state when the rows above come and go.
                  key: const ValueKey('field-row'),
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('quick-add-field'),
                          controller: _text,
                          focusNode: _focus,
                          minLines: 1,
                          // Several lines so that a pasted list keeps its
                          // breaks; plain text type so that Enter submits.
                          maxLines: 4,
                          keyboardType: TextInputType.text,
                          textInputAction: TextInputAction.done,
                          textCapitalization: TextCapitalization.sentences,
                          // Replaces the default, which would drop the focus.
                          onEditingComplete: _submit,
                          decoration: const InputDecoration(
                            hintText: 'Adicionar: 2 leite, café 500g…',
                            hintMaxLines: 1,
                            prefixIcon: Icon(Icons.add_rounded),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      if (count > 1)
                        FilledButton(
                          key: const Key('quick-add-button'),
                          onPressed: _submit,
                          child: Text(
                            'Adicionar $count',
                            // The field needs the room more than the button.
                            textScaler: MediaQuery.textScalerOf(context)
                                .clamp(maxScaleFactor: 1.3),
                          ),
                        )
                      else
                        IconButton.filled(
                          key: const Key('quick-add-button'),
                          tooltip: 'Adicionar',
                          onPressed: count == 0 ? null : _submit,
                          icon: const Icon(Icons.arrow_upward_rounded),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LastAdded extends ConsumerWidget {
  const _LastAdded({super.key, required this.id, required this.onUse});
  final String id;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(itemsByIdProvider.select((m) => rowSignature(m[id])));
    final item = ref.read(itemsByIdProvider)[id];
    if (item == null) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(item.name, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(width: 4),
        QtyStepper(
          value: item.qty,
          unit: item.unit,
          itemName: item.name,
          onChanged: (v) {
            onUse();
            if (v <= 0) {
              removeItem(context, ref, item);
            } else {
              editItem(ref, id, (now) => now.copyWith(qty: v));
            }
          },
        ),
      ],
    );
  }
}
