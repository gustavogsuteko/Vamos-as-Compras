import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import 'app_sheet.dart';

/// Answer of [showMoneyKeypad]. [cents] null means "remove the price".
class MoneyEntry {
  const MoneyEntry(this.cents);
  final int? cents;
}

/// Asks for an amount typed in cents (1 2 9 9 = R$ 12,99) on the app's own
/// keypad. Returns null when closed without changes.
///
/// With [qty] other than 1, the person can type the price of one unit instead
/// of the line's; [initialCents] and the answer are ALWAYS the line's total.
/// [hint] is a reference such as "Da última vez: R$ 4,59 no Condor (12/11)".
Future<MoneyEntry?> showMoneyKeypad(
  BuildContext context, {
  required String title,
  int? initialCents,
  double qty = 1,
  String unit = 'un',
  String? hint,
}) => showAppSheet<MoneyEntry>(
  context,
  title: title,
  scrollable: false,
  builder: (_) => _MoneyKeypad(
    initialCents: initialCents,
    qty: qty,
    unit: unit,
    hint: hint,
  ),
);

class _MoneyKeypad extends StatefulWidget {
  const _MoneyKeypad({
    required this.initialCents,
    required this.qty,
    required this.unit,
    required this.hint,
  });
  final int? initialCents;
  final double qty;
  final String unit;
  final String? hint;

  @override
  State<_MoneyKeypad> createState() => _MoneyKeypadState();
}

class _MoneyKeypadState extends State<_MoneyKeypad> {
  static const _max = 99999999; // R$ 999.999,99

  late int? _cents = widget.initialCents;

  /// The first digit replaces the amount that was already there.
  late bool _replace = widget.initialCents != null;
  late bool _perUnit = _hasQty && widget.initialCents == null;

  bool get _hasQty => widget.qty > 0 && widget.qty != 1;

  int? get _total => _replace
      ? widget.initialCents
      : _cents == null || !_perUnit
      ? _cents
      : (_cents! * widget.qty).round();

  /// An amount already typed is kept (it was typed in the wrong mode); the
  /// price that was there is converted, so it still means the same.
  void _setPerUnit(bool perUnit) => setState(() {
    _perUnit = perUnit;
    if (_replace) {
      final total = widget.initialCents!;
      _cents = perUnit ? (total / widget.qty).round() : total;
    }
  });

  void _digits(String digits) {
    final next = int.parse('${_replace ? 0 : _cents ?? 0}$digits');
    if (next > _max) return;
    HapticFeedback.selectionClick();
    setState(() {
      _cents = next;
      _replace = false;
    });
  }

  void _erase() {
    if (_cents == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      _cents = _cents! < 10 ? null : _cents! ~/ 10;
      _replace = false;
    });
  }

  void _clear() => setState(() {
    _cents = null;
    _replace = false;
  });

  void _ok() {
    final total = _total;
    if (total == null && widget.initialCents == null) return;
    Navigator.of(context)
        .pop(total == widget.initialCents ? null : MoneyEntry(total));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final c = event.character;
    if (c != null && RegExp(r'^[0-9]$').hasMatch(c)) {
      _digits(c);
    } else if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _erase();
    } else if (node.hasPrimaryFocus &&
        event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
      _ok();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final hadPrice = widget.initialCents != null;
    final each = widget.unit.toLowerCase() == 'un'
        ? 'cada'
        : 'por ${widget.unit}';
    final amount = formatCents(_cents ?? 0);

    Widget row(List<Widget> keys) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        spacing: 8,
        children: [for (final k in keys) Expanded(child: k)],
      ),
    );
    Widget digit(String d) => _Key(
      label: d,
      onTap: () => _digits(d),
      child: Text(
        d,
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
      ),
    );

    final top = <Widget>[
      if (_hasQty) ...[
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: true, label: Text(each)),
            const ButtonSegment(value: false, label: Text('total')),
          ],
          selected: {_perUnit},
          onSelectionChanged: (s) => _setPerUnit(s.first),
        ),
        const SizedBox(height: 8),
      ],
      Semantics(
        liveRegion: true,
        label: _cents == null ? 'Sem preço' : amount,
        excludeSemantics: true,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            amount,
            key: const Key('money-amount'),
            textScaler: MediaQuery.textScalerOf(context)
                .clamp(maxScaleFactor: 1.3),
            style: text.displaySmall!.copyWith(
              fontSize: 40,
              height: 1.2,
              color: _cents == null
                  ? colors.onSurfaceVariant
                  : colors.secondary,
            ),
          ),
        ),
      ),
    ];
    final info = <Widget>[
      if (_hasQty)
        Text(
          _perUnit
              ? '${formatQty(widget.qty, widget.unit)} × $amount'
                    ' = ${formatCents(_total ?? 0)}'
              : 'Valor de ${formatQty(widget.qty, widget.unit)}',
          textAlign: TextAlign.center,
          style: text.bodyLarge,
        ),
      if (widget.hint != null)
        Text(widget.hint!, textAlign: TextAlign.center, style: text.bodySmall),
    ];
    final keys = <Widget>[
      const SizedBox(height: 12),
      row([digit('1'), digit('2'), digit('3')]),
      row([digit('4'), digit('5'), digit('6')]),
      row([digit('7'), digit('8'), digit('9')]),
      row([
        digit('00'),
        digit('0'),
        _Key(
          label: 'Apagar',
          onTap: _erase,
          onLongPress: _clear,
          child: const Icon(Icons.backspace_outlined),
        ),
      ]),
    ];
    Widget column(List<Widget> children) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );

    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: column([
        Flexible(
          // Keys stay in view with large text; on short screens
          // (landscape) everything above OK scrolls instead.
          child: LayoutBuilder(
            builder: (context, box) => box.maxHeight >= 440
                ? column([
                    ...top,
                    Flexible(child: SingleChildScrollView(child: column(info))),
                    ...keys,
                  ])
                : SingleChildScrollView(
                    child: column([...top, ...info, ...keys]),
                  ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 64)),
                onPressed: () =>
                    Navigator.of(context)
                        .pop(hadPrice ? const MoneyEntry(null) : null),
                child: Text(
                  hadPrice ? 'Limpar preço' : 'Pular',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            Expanded(
              // Even halves with large text, so that words do not break.
              flex: MediaQuery.textScalerOf(context).scale(10) > 13 ? 1 : 2,
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(64, 64)),
                onPressed: _cents == null && !hadPrice ? null : _ok,
                child: const Text('OK'),
              ),
            ),
          ],
        ),
      ]),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.label,
    required this.onTap,
    required this.child,
    this.onLongPress,
  });
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          canRequestFocus: false,
          child: SizedBox(
            height: 64,
            child: Center(
              child: DefaultTextStyle(
                style: theme.textTheme.titleLarge!.copyWith(fontSize: 26),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
