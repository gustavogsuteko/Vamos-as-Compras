import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';

/// − value ＋. Tapping the value lets the person type an exact quantity.
///
/// Reacts at once and keeps counting while the parent catches up, so quick
/// taps are never lost. In lists, give it a key based on the item's id.
class QtyStepper extends StatefulWidget {
  const QtyStepper({
    super.key,
    required this.value,
    required this.unit,
    required this.onChanged,
    this.min = 0,
    this.step,
    this.itemName,
    this.buttonSize = 48,
  });

  final double value, min;
  final String unit;
  final ValueChanged<double> onChanged;

  /// Defaults to 0.5 for kg/L, 100 for g/ml and 1 for anything else.
  final double? step;

  /// Makes the buttons' names unique for screen readers: "Aumentar café".
  final String? itemName;

  /// Use 64 in shopping mode.
  final double buttonSize;

  @override
  State<QtyStepper> createState() => _QtyStepperState();
}

class _QtyStepperState extends State<QtyStepper> {
  late double _value = widget.value;
  Timer? _settle;

  double get _step =>
      widget.step ??
      switch (widget.unit.toLowerCase()) {
        'kg' || 'l' => .5,
        'g' || 'ml' => 100,
        _ => 1,
      };

  @override
  void didUpdateWidget(QtyStepper old) {
    super.didUpdateWidget(old);
    // While tapping, late echoes of previous taps must not rewind the value.
    if (_settle == null) _value = widget.value;
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  void _set(double next) {
    final v = math.max(widget.min, (next * 1000).round() / 1000);
    if (v == _value) return;
    HapticFeedback.selectionClick();
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 800), () {
      _settle = null;
      if (_value != widget.value) setState(() => _value = widget.value);
    });
    setState(() => _value = v);
    widget.onChanged(v);
  }

  Future<void> _type() async {
    final v = await showDialog<double>(
      context: context,
      builder: (_) =>
          _QtyDialog(value: _value, unit: widget.unit, min: widget.min),
    );
    if (v != null && mounted) _set(v);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final suffix = widget.itemName == null ? '' : ' ${widget.itemName}';
    final text = formatQty(_value, widget.unit);

    Widget button(IconData icon, String label, VoidCallback? onPressed) =>
        IconButton.filledTonal(
          tooltip: '$label$suffix',
          onPressed: onPressed,
          icon: Icon(icon),
          style: IconButton.styleFrom(
            fixedSize: Size.square(widget.buttonSize),
            backgroundColor: theme.colorScheme.primaryContainer,
            foregroundColor: theme.colorScheme.onPrimaryContainer,
          ),
        );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(
          Icons.remove_rounded,
          'Diminuir',
          _value > widget.min ? () => _set(_value - _step) : null,
        ),
        Flexible(
          child: Semantics(
            button: true,
            liveRegion: true,
            label: 'Quantidade$suffix: $text',
            hint: 'digitar outra quantidade',
            excludeSemantics: true,
            onTap: _type,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _type,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: 64,
                  minHeight: widget.buttonSize,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Text(
                      text,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        button(Icons.add_rounded, 'Aumentar', () => _set(_value + _step)),
      ],
    );
  }
}

class _QtyDialog extends StatefulWidget {
  const _QtyDialog({
    required this.value,
    required this.unit,
    required this.min,
  });
  final double value, min;
  final String unit;

  @override
  State<_QtyDialog> createState() => _QtyDialogState();
}

class _QtyDialogState extends State<_QtyDialog> {
  late final _text = TextEditingController(text: _plain(widget.value));
  String? _error;

  // No thousands separator: it would be ambiguous when typed back.
  static String _plain(double v) =>
      (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v').replaceAll(
        '.',
        ',',
      );

  @override
  void initState() {
    super.initState();
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final v = parseQty(_text.text);
    if (v == null) {
      setState(() => _error = 'Digite um número, como 1,5');
    } else if (v < widget.min) {
      setState(() => _error = 'O mínimo é ${formatQty(widget.min)}');
    } else {
      Navigator.of(context).pop(v);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Quantidade'),
    content: TextField(
      controller: _text,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
        LengthLimitingTextInputFormatter(9),
      ],
      decoration: InputDecoration(suffixText: widget.unit, errorText: _error),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _submit, child: const Text('OK')),
    ],
  );
}
