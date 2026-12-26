import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../data/providers.dart';
import '../../widgets/widgets.dart';
import '../home/prefs.dart';
import '../receipt/receipt_flow_screen.dart';
import 'item_sheet.dart';
import 'list_logic.dart';

/// Review before closing the trip: market, amount paid and what goes to the
/// pantry. Unchecked items stay on the list.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  late final _market = TextEditingController(
    text: ref.read(prefsProvider).market,
  );

  /// Null = the sum of the items.
  int? _typedTotal;

  /// Items the person does not want in the pantry.
  final _leftOut = <String>{};

  /// How much went to stock, typed for items bought in another measure.
  final _stockText = <String, String>{};
  String? _stockError;
  bool _saving = false;

  @override
  void dispose() {
    _market.dispose();
    super.dispose();
  }

  Future<void> _editTotal(int current) async {
    final entry = await showMoneyKeypad(
      context,
      title: 'Total pago no caixa',
      initialCents: current == 0 ? null : current,
    );
    if (entry != null && mounted) setState(() => _typedTotal = entry.cents);
  }

  void _save(Closing closing, int total) {
    if (_saving) return;
    final answers = <String, double>{};
    for (final i in closing.otherMeasure) {
      final typed = _stockText[i.id]?.trim() ?? '';
      if (typed.isEmpty) continue;
      final qty = parseQty(typed);
      if (qty == null || qty <= 0) {
        setState(() => _stockError = i.id);
        return;
      }
      answers[i.id] = qty;
    }
    _saving = true;
    final market = _market.text.trim();
    final result = closing.build(
      market: market,
      totalCents: total,
      byName: ref.read(currentUserProvider).value?.name ?? '',
      at: DateTime.now(),
      createInPantry: {
        for (final i in closing.unlinked)
          if (!_leftOut.contains(i.id)) i.id,
      },
      stockAnswers: answers,
    );
    ref
        .read(houseRepositoryProvider)
        .closePurchase(
          result.purchase,
          listItemIds: result.listItemIds,
          newPantryItems: result.created,
        );
    if (market.isNotEmpty) {
      ref.read(prefsProvider.notifier).change(market: market);
    }
    HapticFeedback.mediumImpact();
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).popUntil((r) => r.isFirst);
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Compra guardada. Veja no Histórico.')),
      );
  }

  void _receipt() => Navigator.of(context).pushReplacement(
    MaterialPageRoute<void>(builder: (_) => const ReceiptFlowScreen()),
  );

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(listProvider).value ?? const <ListItem>[];
    final pantry = ref.watch(pantryProvider).value;
    final markets = ref.watch(marketsProvider).value ?? const <String>[];
    final checked = items.where((i) => i.checked).toList();
    final text = Theme.of(context).textTheme;

    if (checked.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Fechar a compra')),
        body: const EmptyState(
          icon: Icons.shopping_cart_checkout_rounded,
          title: 'Nada para fechar',
          message:
              'Nenhum item está marcado. Se a compra foi fechada no outro '
              'celular, ela já aparece no Histórico.',
        ),
      );
    }

    final closing = Closing(checked, pantry);
    final totals = cartTotals(items);
    final total = _typedTotal ?? totals.cents;
    final unpriced = checked.where((i) => i.paidCents == null).toList();
    final left = items.length - checked.length;
    final difference = total - totals.cents;

    Widget section(String title, [String? help]) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(title, style: text.titleMedium)),
          if (help != null) Text(help, style: text.bodySmall),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Fechar a compra')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text('Total pago', style: text.titleMedium),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('checkout-total'),
              onPressed: () => _editTotal(total),
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.edit_rounded),
              label: Text(
                total == 0 ? 'Informar o total' : formatCents(total),
                style: text.displaySmall,
              ),
            ),
          ),
          Text(
            [
              '${itemsLabel(checked.length)} no carrinho',
              if (unpriced.isNotEmpty) '${unpriced.length} sem preço',
              if (_typedTotal != null && difference != 0)
                difference < 0
                    ? '${formatCents(-difference)} a menos que a soma dos itens'
                    : '${formatCents(difference)} a mais que a soma dos itens',
            ].join(' · '),
            style: text.bodyMedium,
          ),
          if (left > 0)
            Text(
              left == 1
                  ? '1 item não marcado continua na lista'
                  : '$left itens não marcados continuam na lista',
              style: text.bodyMedium,
            ),
          section('Mercado'),
          TextField(
            key: const Key('checkout-market'),
            controller: _market,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              hintText: 'Onde vocês compraram?',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final m in markets)
                ChoiceChip(
                  label: Text(m),
                  selected: _market.text.trim() == m,
                  onSelected: (on) =>
                      setState(() => _market.text = on ? m : ''),
                ),
            ],
          ),
          if (unpriced.isNotEmpty) ...[
            section(
              'Sem preço',
              'Opcional. Ficam fora das comparações de preço.',
            ),
            for (final i in unpriced)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(i.name),
                subtitle: Text(formatQty(i.qty, i.unit)),
                trailing: const Icon(Icons.payments_outlined),
                onTap: () => askPrice(context, ref, i.id),
              ),
          ],
          if (closing.otherMeasure.isNotEmpty) ...[
            section(
              'Quanto entra na despensa?',
              'A despensa usa outra medida para estes. Em branco, a compra é '
                  'guardada, mas o estoque não muda.',
            ),
            for (final i in closing.otherMeasure)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextFormField(
                  key: ValueKey('stock:${i.id}'),
                  initialValue: _stockText[i.id],
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText:
                        '${formatQty(i.qty, i.unit)} de ${i.name}, '
                        'no total',
                    suffixText: closing.pantryOf(i)!.unit,
                    errorText: _stockError == i.id
                        ? 'Digite um número, como 10 ou 1,5'
                        : null,
                  ),
                  onChanged: (v) {
                    _stockText[i.id] = v;
                    if (_stockError == i.id) {
                      setState(() => _stockError = null);
                    }
                  },
                ),
              ),
          ],
          if (closing.unlinked.isNotEmpty) ...[
            section(
              'Guardar também na despensa?',
              'Estes ainda não estão lá. Desmarque o que não quer acompanhar.',
            ),
            for (final i in closing.unlinked)
              CheckboxListTile(
                key: ValueKey('pantry:${i.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(i.name),
                subtitle: Text(formatQty(i.qty, i.unit)),
                value: !_leftOut.contains(i.id),
                onChanged: (on) => setState(
                  () => on! ? _leftOut.remove(i.id) : _leftOut.add(i.id),
                ),
              ),
          ],
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: _receipt,
            icon: const Icon(Icons.receipt_long_rounded),
            label: const Text('Fechar pelo cupom fiscal'),
          ),
          const SizedBox(height: 4),
          Text(
            'O cupom traz os preços e vale no lugar deste resumo. Se preferir, '
            'guarde agora e leia o cupom depois, no Histórico.',
            style: text.bodySmall,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: FilledButton(
            key: const Key('checkout-save'),
            onPressed: () => _save(closing, total),
            child: const Text('Guardar compra'),
          ),
        ),
      ),
    );
  }
}
