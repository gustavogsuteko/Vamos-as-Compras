import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import 'receipt_draft.dart';
import 'receipt_matcher.dart';

/// Edits [item] in place. Returns true when something was saved.
Future<bool> showReceiptItemSheet(BuildContext context, DraftItem item) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ItemSheet(item: item),
    ) ??
    false;

class _ItemSheet extends StatefulWidget {
  const _ItemSheet({required this.item});
  final DraftItem item;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item.name);
  late final _qty = TextEditingController(
      text: widget.item.qty == null
          ? ''
          : formatQty(widget.item.qty!).replaceAll('.', ''));
  late final _price =
      TextEditingController(text: e4ToText(widget.item.unitPriceE4));
  late final _total =
      TextEditingController(text: centsToText(widget.item.totalCents));
  late final _discount = TextEditingController(
      text: widget.item.discountCents == 0
          ? ''
          : centsToText(widget.item.discountCents));
  late String _unit = widget.item.unit;

  @override
  void dispose() {
    for (final c in [_name, _qty, _price, _total, _discount]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final item = widget.item;
    if (_unit != item.unit ||
        parseQty(_qty.text) != item.qty ||
        _name.text.trim() != item.name) {
      item.clearStock();
    }
    item
      ..name = _name.text.trim()
      ..qty = parseQty(_qty.text)
      ..unit = _unit
      ..unitPriceE4 = parseTypedMoneyE4(_price.text)
      ..totalCents = parseTypedCents(_total.text)
      ..discountCents = parseTypedCents(_discount.text) ?? 0
      ..recheck();
    Navigator.of(context).pop(true);
  }

  String? _optionalMoney(String? v, {bool cents = true}) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return null;
    final ok = cents ? parseTypedCents(t) : parseTypedMoneyE4(t);
    return ok == null ? 'Use um valor como 12,90' : null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const gap = SizedBox(height: 16);
    const money = TextInputType.numberWithOptions(decimal: true);
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Conferir item', style: theme.textTheme.titleLarge),
              if (widget.item.rawText.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Lido no cupom:', style: theme.textTheme.labelLarge),
                Text(
                  widget.item.rawText,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFamily: 'monospace',
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              gap,
              TextFormField(
                key: const Key('item-name'),
                controller: _name,
                decoration: const InputDecoration(labelText: 'Produto'),
                textCapitalization: TextCapitalization.sentences,
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Informe o produto' : null,
              ),
              gap,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('item-qty'),
                      controller: _qty,
                      keyboardType: money,
                      decoration:
                          const InputDecoration(labelText: 'Quantidade'),
                      validator: (v) => (parseQty(v ?? '') ?? 0) <= 0
                          ? 'Informe a quantidade'
                          : null,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _unit,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Unidade'),
                      items: [
                        for (final u in {...receiptUnits, _unit})
                          DropdownMenuItem(value: u, child: Text(u)),
                      ],
                      onChanged: (v) => setState(() => _unit = v ?? _unit),
                    ),
                  ),
                ],
              ),
              gap,
              TextFormField(
                key: const Key('item-price'),
                controller: _price,
                keyboardType: money,
                decoration: const InputDecoration(
                    labelText: 'Valor unitário (opcional)', prefixText: 'R\$ '),
                validator: (v) => _optionalMoney(v, cents: false),
              ),
              gap,
              TextFormField(
                key: const Key('item-total'),
                controller: _total,
                keyboardType: money,
                decoration: const InputDecoration(
                    labelText: 'Total do item', prefixText: 'R\$ '),
                validator: _optionalMoney,
              ),
              gap,
              TextFormField(
                key: const Key('item-discount'),
                controller: _discount,
                keyboardType: money,
                decoration: const InputDecoration(
                    labelText: 'Desconto neste item (opcional)',
                    prefixText: 'R\$ '),
                validator: (v) {
                  final bad = _optionalMoney(v);
                  if (bad != null) return bad;
                  final total = parseTypedCents(_total.text);
                  final off = parseTypedCents(v ?? '') ?? 0;
                  return total != null && off > total
                      ? 'Maior que o total do item'
                      : null;
                },
              ),
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _save,
                child: const Text('Pronto'),
              ),
              const SizedBox(height: 8),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chooses where [item] goes in the pantry. Returns true when it changed.
Future<bool> showReceiptLinkSheet(
  BuildContext context,
  DraftItem item,
  List<MatchCandidate> ranked,
) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _LinkSheet(item: item, ranked: ranked),
    ) ??
    false;

class _LinkSheet extends StatefulWidget {
  const _LinkSheet({required this.item, required this.ranked});
  final DraftItem item;
  final List<MatchCandidate> ranked;

  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  late final _newName = TextEditingController(
      text: widget.item.newPantryName.isNotEmpty
          ? widget.item.newPantryName
          : readableName(widget.item.name));
  String _query = '';

  @override
  void dispose() {
    _newName.dispose();
    super.dispose();
  }

  void _pick(MatchCandidate? c) {
    widget.item
      ..applyMatch(c)
      ..linkChosen = true
      ..newPantryName = '';
    Navigator.of(context).pop(true);
  }

  void _create() {
    final name = _newName.text.trim();
    if (name.isEmpty) return;
    widget.item
      ..link = PantryLink.create
      ..linkChosen = true
      ..pantryItemId = null
      ..newPantryName = name
      ..clearStock();
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = normalizeName(_query);
    final shown = [
      for (final c in widget.ranked)
        if (q.isEmpty || normalizeName(c.name).contains(q)) c,
    ];
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .8,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('O que é "${widget.item.name}"?',
                style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              key: const Key('new-pantry-name'),
              controller: _newName,
              decoration:
                  const InputDecoration(labelText: 'Nome do item novo'),
              onSubmitted: (_) => _create(),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _create,
              icon: const Icon(Icons.add),
              label: const Text('Criar na despensa'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => _pick(null),
              child: const Text('Não guardar na despensa'),
            ),
            if (widget.ranked.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('Ou escolha um que já existe',
                  style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              TextField(
                key: const Key('link-search'),
                decoration: const InputDecoration(
                  labelText: 'Buscar',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              for (final c in shown)
                ListTile(
                  minTileHeight: 56,
                  contentPadding: EdgeInsets.zero,
                  title: Text(c.name),
                  subtitle: Text([
                    if (c.pantryItemId != null) 'Na despensa',
                    if (c.listItemId != null) 'Na lista',
                    if (c.boughtIndex != null) 'Marcado na compra',
                    if (c.score >= matchThreshold) 'Parecido',
                  ].join(' · ')),
                  selected: c.pantryItemId != null
                      ? c.pantryItemId == widget.item.pantryItemId
                      : c.listItemId != null
                          ? c.listItemId == widget.item.listItemId
                          : c.boughtIndex == widget.item.boughtIndex,
                  onTap: () => _pick(c),
                ),
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Nada encontrado com esse nome.'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Asks how much of [item] enters a pantry counted in [unit]. True when set.
Future<bool> showReceiptStockDialog(
  BuildContext context,
  DraftItem item,
  String unit,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _StockDialog(item: item, unit: unit),
    ) ??
    false;

class _StockDialog extends StatefulWidget {
  const _StockDialog({required this.item, required this.unit});
  final DraftItem item;
  final String unit;

  @override
  State<_StockDialog> createState() => _StockDialogState();
}

class _StockDialogState extends State<_StockDialog> {
  late final _qty = TextEditingController(text: () {
    final q = widget.item.stockIn(widget.unit).qty;
    return q == null ? '' : formatQty(q).replaceAll('.', '');
  }());
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  void _save() {
    final v = parseQty(_qty.text);
    if (v == null || v <= 0) {
      setState(() => _error = 'Informe a quantidade');
      return;
    }
    // Answering is choosing: automatic matching leaves this item alone.
    widget.item
      ..setStock(v, widget.unit)
      ..linkChosen = true;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: const Text('Quanto entra na despensa?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${widget.item.name}: '
                '${formatQty(widget.item.qty!, widget.item.unit)} no cupom. '
                'O valor pago não muda.'),
            const SizedBox(height: 16),
            TextField(
              key: const Key('stock-qty'),
              controller: _qty,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Quantidade em ${widget.unit}',
                errorText: _error,
              ),
              onSubmitted: (_) => _save(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(onPressed: _save, child: const Text('Usar')),
        ],
      );
}
