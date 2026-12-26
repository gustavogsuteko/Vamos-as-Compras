import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/planner.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import 'pantry_logic.dart';
import 'photo_picker.dart';

const pantryUnits = ['un', 'pct', 'cx', 'dz', 'kg', 'g', 'L', 'ml'];

/// New item when [item] is null; [initialName] prefills it (e.g. the search).
Future<void> showPantryItemForm(
  BuildContext context, {
  PantryItem? item,
  String initialName = '',
}) => showAppSheet<void>(
  context,
  title: item == null ? 'Novo item da despensa' : 'Editar item',
  builder: (_) => PantryItemForm(item: item, initialName: initialName),
);

class PantryItemForm extends ConsumerStatefulWidget {
  const PantryItemForm({super.key, this.item, this.initialName = ''});
  final PantryItem? item;
  final String initialName;

  @override
  ConsumerState<PantryItemForm> createState() => _PantryItemFormState();
}

class _PantryItemFormState extends ConsumerState<PantryItemForm> {
  final _name = TextEditingController();
  final _qty = TextEditingController();
  final _min = TextEditingController();
  final _target = TextEditingController();
  final _nameFocus = FocusNode();

  String _category = 'outros';
  String _unit = 'un';
  bool _categoryChosen = false, _unitChosen = false, _limitsEdited = false;
  ItemPhoto? _photo;
  String? _photoFor;
  String? _nameError, _numberError, _saved;

  bool get _isNew => widget.item == null;
  String get _key => normalizeName(_name.text);

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    if (item == null) {
      _name.text = widget.initialName;
      _qty.text = '1';
      _suggestLimits();
    } else {
      _name.text = item.name;
      _category = categories.containsKey(item.category)
          ? item.category
          : 'outros';
      _unit = item.unit;
      _min.text = _plain(item.minQty);
      _target.text = _plain(item.targetQty);
      _categoryChosen = _unitChosen = _limitsEdited = true;
      if (item.imageUrl != null) {
        _photo = (url: item.imageUrl!, credit: item.imageCredit);
        _photoFor = _key;
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _qty, _min, _target]) {
      c.dispose();
    }
    _nameFocus.dispose();
    super.dispose();
  }

  /// No thousands separator: it would be ambiguous when read back.
  static String _plain(double v) =>
      (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v').replaceAll(
        '.',
        ',',
      );

  void _suggestLimits() {
    if (_limitsEdited) return;
    _min.text = _plain(quickStep(_unit));
    _target.text = _plain(quickStep(_unit) * 2);
  }

  /// A picture belongs to the product it was chosen for: not to a renamed one.
  ItemPhoto? get _currentPhoto => _photoFor == _key ? _photo : null;

  String? _emojiFor(Catalog? catalog) {
    final old = widget.item;
    return old != null && normalizeName(old.name) == _key && old.emoji != null
        ? old.emoji
        : catalog?.exact(_name.text)?.emoji;
  }

  void _pick(CatalogProduct p) => setState(() {
    _name.text = p.name;
    _name.selection = TextSelection.collapsed(offset: p.name.length);
    _category = categories.containsKey(p.category) ? p.category : 'outros';
    // Changing the unit of an existing item would change what its stock means.
    if (_isNew) _unit = p.unit;
    _nameError = null;
    _suggestLimits();
  });

  bool _save() {
    final name = _name.text.trim();
    final duplicate = ref
        .read(pantryByIdProvider)
        .values
        .where((i) => i.id != widget.item?.id && normalizeName(i.name) == _key)
        .firstOrNull;
    // Typed in full without tapping the suggestion: still fill what it knows.
    final catalog = ref.read(catalogProvider).value;
    final known = catalog?.exact(name);
    if (known != null && _isNew) {
      if (!_categoryChosen) _category = known.category;
      if (!_unitChosen) {
        _unit = known.unit;
        _suggestLimits();
      }
    }
    final qty = _isNew ? parseQty(_qty.text) : 0.0;
    final min = parseQty(_min.text), target = parseQty(_target.text);
    setState(() {
      _saved = null;
      _nameError = name.isEmpty
          ? 'Diga o nome do produto'
          : duplicate != null
          ? '${duplicate.name} já está na despensa'
          : null;
      _numberError = qty == null || min == null || target == null
          ? 'Use números, como 2 ou 1,5'
          : target < min
          ? 'A meta deve ser igual ou maior que o aviso'
          : null;
    });
    if (_nameError != null || _numberError != null) return false;

    final repo = ref.read(houseRepositoryProvider);
    final photo = _currentPhoto;
    repo.savePantryItem(
      PantryItem(
        id: widget.item?.id ?? repo.newId(),
        name: name,
        category: _category,
        unit: _unit,
        qty: widget.item?.qty ?? qty!,
        minQty: min!,
        targetQty: target!,
        emoji: _emojiFor(catalog),
        imageUrl: photo?.url,
        imageCredit: photo?.credit,
      ),
      isNew: _isNew,
    );
    return true;
  }

  void _saveAndClose() {
    if (_save()) Navigator.pop(context);
  }

  void _saveAndContinue() {
    if (!_save()) return;
    setState(() {
      _saved = _name.text.trim();
      _name.clear();
      _qty.text = '1';
      _photo = null;
      _photoFor = null;
      _category = 'outros';
      _unit = 'un';
      _categoryChosen = _unitChosen = _limitsEdited = false;
      _suggestLimits();
    });
    _nameFocus.requestFocus();
  }

  Widget _number(TextEditingController c, String label, {bool limit = false}) =>
      TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next,
        onTap: () => c.selection = TextSelection(
          baseOffset: 0,
          extentOffset: c.text.length,
        ),
        onChanged: (_) {
          if (limit) _limitsEdited = true;
        },
        decoration: InputDecoration(labelText: label),
      );

  Widget _suggestions(Catalog? catalog) {
    final text = _name.text;
    final options = catalog == null || _key.isEmpty || widget.item?.name == text
        ? const <CatalogProduct>[]
        : catalog.search(text, limit: 6);
    if (options.isEmpty || options.any((p) => p.name == text)) {
      return const SizedBox(height: 12);
    }
    return SizedBox(
      height: 56,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: options.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) => Center(
          child: ActionChip(
            key: ValueKey(options[i].id),
            label: Text('${options[i].emoji} ${options[i].name}'),
            onPressed: () => _pick(options[i]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final catalog = ref.watch(catalogProvider).value;
    final unitChanged = !_isNew && _unit != widget.item!.unit;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _name,
          focusNode: _nameFocus,
          autofocus: _isNew,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() => _nameError = null),
          decoration: InputDecoration(
            labelText: 'Produto',
            errorText: _nameError,
          ),
        ),
        _suggestions(catalog),
        PhotoPicker(
          name: _name.text.trim(),
          emoji: _emojiFor(catalog),
          photo: _currentPhoto,
          onChanged: (p) => setState(() {
            _photo = p;
            _photoFor = _key;
          }),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: ValueKey('category-$_category'),
          initialValue: _category,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Categoria'),
          items: [
            for (final c in categories.entries)
              DropdownMenuItem(value: c.key, child: Text(c.value)),
          ],
          onChanged: (v) => setState(() {
            _category = v!;
            _categoryChosen = true;
          }),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_isNew) ...[
              Expanded(child: _number(_qty, 'Tenho em casa')),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('unit-$_unit'),
                initialValue: _unit,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Unidade',
                  helperText: unitChanged
                      ? 'A quantidade e o histórico não são convertidos: '
                            'confira a contagem'
                      : null,
                  helperMaxLines: 3,
                ),
                items: [
                  for (final u in {...pantryUnits, _unit})
                    DropdownMenuItem(value: u, child: Text(u)),
                ],
                onChanged: (v) => setState(() {
                  _unit = v!;
                  _unitChosen = true;
                  _suggestLimits();
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _number(_min, 'Avisar com', limit: true)),
            const SizedBox(width: 12),
            Expanded(child: _number(_target, 'Meta em casa', limit: true)),
          ],
        ),
        if (_numberError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _numberError!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        if (_saved != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text('$_saved está na despensa. Qual o próximo?'),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _saveAndClose, child: const Text('Salvar')),
        if (_isNew)
          TextButton(
            onPressed: _saveAndContinue,
            child: const Text('Salvar e adicionar outro'),
          ),
      ],
    );
  }
}
