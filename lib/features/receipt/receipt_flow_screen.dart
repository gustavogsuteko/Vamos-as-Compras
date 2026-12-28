import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../data/providers.dart';
import '../list/list_logic.dart';
import 'access_key.dart';
import 'receipt_draft.dart';
import 'receipt_item_sheet.dart';
import 'receipt_matcher.dart';
import 'receipt_ocr.dart';
import 'receipt_parser.dart';
import 'receipt_reconcile.dart';

final _day = DateFormat('dd/MM/yyyy');
const _button = Size(48, 48);

/// What to do with an item ticked in the list that is not on the receipt.
enum _Ticked {
  include('Incluir sem valor'),
  untick('Desmarcar'),
  leave('Deixar marcado');

  const _Ticked(this.label);
  final String label;
}

enum _Step { capture, review, saved }

class _Page {
  _Page(this.path);
  final String path;

  /// Null while reading or after a failure.
  List<OcrFragment>? fragments;
  bool failed = false;
  bool get loading => fragments == null && !failed;
}

/// Capture -> review -> save. Pops with the saved [Purchase], or null.
/// Open only with a signed-in user who has a house.
class ReceiptFlowScreen extends ConsumerStatefulWidget {
  const ReceiptFlowScreen({super.key});

  @override
  ConsumerState<ReceiptFlowScreen> createState() => _ReceiptFlowScreenState();
}

class _ReceiptFlowScreenState extends ConsumerState<ReceiptFlowScreen> {
  var _step = _Step.capture;
  final _pages = <_Page>[];
  bool _picking = false;

  String? _qrRaw;

  /// From the QR code (preferred) and from the photos.
  String? _qrKey, _ocrKey;
  String? get _key => _qrKey ?? _ocrKey;

  List<String> _warnings = const [];
  List<String> _unreadRows = const [];
  final _items = <DraftItem>[];
  int _nextItem = 0;
  DateTime _date = DateTime.now();
  bool _dateRead = false;

  bool _addToPantry = true;

  /// Is this receipt the shopping already closed from the list? Unanswered
  /// until it is evident or the user says so.
  bool _answered = false;
  String? _replacesId;

  /// Pantry ids ticked in the list, absent from the receipt, that the user
  /// decided to take out of the stock. Nothing leaves without that choice.
  final _dropped = <String>{};

  /// Answers by list item id, when the shopping was not closed yet.
  final _ticked = <String, _Ticked>{};

  String? _fallbackId;
  Purchase? _saved;

  final _market = TextEditingController();
  final _total = TextEditingController();
  final _discount = TextEditingController();
  final _surcharge = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (ref.read(receiptOcrProvider).isSupported) {
      unawaited(ref.read(receiptPhotosProvider).recover().then(_addPhotos));
    }
  }

  @override
  void dispose() {
    for (final c in [_market, _total, _discount, _surcharge]) {
      c.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------- capture

  Future<void> _pick(Future<List<String>> Function() source) async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      _addPhotos(await source());
    } catch (_) {
      _say('Não consegui abrir as fotos. Verifique a permissão nos ajustes do '
          'celular ou digite os itens.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _addPhotos(List<String> paths) {
    if (!mounted || paths.isEmpty) return;
    final added = [for (final p in paths) _Page(p)];
    setState(() => _pages.addAll(added));
    for (final page in added) {
      unawaited(_read(page));
    }
  }

  Future<void> _read(_Page page) async {
    try {
      final found = await ref.read(receiptOcrProvider).read(page.path);
      if (found.isEmpty) {
        page.failed = true;
      } else {
        page.fragments = found;
      }
    } catch (_) {
      page.failed = true;
    }
    if (mounted) setState(() {});
  }

  Future<void> _scanQr() async {
    final raw = await ref.read(receiptQrScannerProvider)(context);
    if (raw == null || !mounted) return;
    final key = extractAccessKey(raw);
    if (key == null) {
      _say('Este QR Code não é de um cupom fiscal.');
      return;
    }
    setState(() {
      _qrRaw = raw;
      _qrKey = key;
    });
  }

  Future<void> _openOfficial() async {
    final uri = officialQueryUri(_qrRaw ?? '');
    if (uri == null) return;
    var opened = false;
    try {
      opened = await ref.read(receiptUrlOpenerProvider)(uri);
    } catch (_) {
      // Reported below, like any other failure to open.
    }
    if (!opened) _say('Não consegui abrir o navegador.');
  }

  ReceiptMatcher _matcher() => ReceiptMatcher(
        pantry: ref.read(pantryProvider).value ?? const [],
        list: ref.read(listProvider).value ?? const [],
        history: ref.read(purchasesProvider).value ?? const [],
        bought: _original?.items ?? const [],
      );

  void _review() {
    final parsed = parseReceipt([
      for (final p in _pages)
        if (p.fragments != null) p.fragments!,
    ]);
    final linked = parsed.items.fold(0, (s, i) => s + i.discountCents);
    setState(() {
      _items
        ..clear()
        ..addAll([
          for (final p in parsed.items) DraftItem.fromParsed(_nextItem++, p),
        ]);
      _warnings = parsed.warnings;
      _unreadRows = parsed.unreadRows;
      _ocrKey = parsed.accessKey;
      _dateRead = parsed.date != null;
      _date = parsed.date ?? DateTime.now();
      _market.text = parsed.market ?? '';
      _total.text = centsToText(parsed.totalCents);
      final general = parsed.discountCents - linked;
      _discount.text = general > 0 ? centsToText(general) : '';
      _surcharge.text =
          parsed.surchargeCents > 0 ? centsToText(parsed.surchargeCents) : '';
      _suggestOriginal();
      _step = _Step.review;
    });
  }

  void _typeByHand() => setState(() {
        _dateRead = true;
        _date = DateTime.now();
        _step = _Step.review;
      });

  // ----------------------------------------------------------------- review

  int get _sum => _items.fold(0, (s, i) => s + (i.paidCents ?? 0));
  int get _expected =>
      _sum -
      (parseTypedCents(_discount.text) ?? 0) +
      (parseTypedCents(_surcharge.text) ?? 0);
  int? get _totalCents => parseTypedCents(_total.text);

  List<PantryItem> get _pantry => ref.read(pantryProvider).value ?? const [];
  List<ListItem> get _list => ref.read(listProvider).value ?? const [];
  List<Purchase> get _purchases =>
      ref.read(purchasesProvider).value ?? const [];

  Purchase? get _sameReceipt => _key == null
      ? null
      : _purchases.where((p) => p.receiptKey == _key).firstOrNull;

  bool _sameDay(Purchase p) => DateUtils.isSameDay(p.at, _date);

  List<Purchase> get _candidates => replaceableBy(
        _purchases,
        at: _date,
        market: _market.text,
        totalCents: _totalCents,
      );

  /// The purchase this receipt will replace.
  Purchase? get _original => _replacesId == null
      ? null
      : _purchases.where((p) => p.id == _replacesId).firstOrNull;

  /// The other phone may have replaced it meanwhile: ask again.
  bool get _originalGone => _replacesId != null && _original == null;

  void _suggestOriginal() {
    final evident = evidentReplacement(
      _candidates,
      market: _market.text,
      totalCents: _totalCents,
      items: _items,
    );
    _answer(evident?.id, answered: evident != null);
  }

  void _answer(String? id, {bool answered = true}) {
    _replacesId = id;
    _answered = answered;
    _dropped.clear();
    final matcher = _matcher();
    for (final i in _items) {
      // Positions refer to one purchase; a link chosen by hand stays.
      if (i.linkChosen) {
        i.boughtIndex = null;
      } else {
        i.applyMatch(matcher.best(i.name, totalCents: i.totalCents));
      }
    }
  }

  /// No key to compare: same day and same total is only a hint.
  Purchase? get _lookalike => _key != null || _totalCents == null
      ? null
      : _purchases
          .where((p) =>
              p.source == PurchaseSource.receipt &&
              _sameDay(p) &&
              p.totalCents == _totalCents)
          .firstOrNull;

  /// When replacing, stock always follows the difference.
  bool get _stock => _original != null || _addToPantry;

  PantryItem? _pantryItem(DraftItem i) => i.link != PantryLink.existing
      ? null
      : _pantry.where((p) => p.id == i.pantryItemId).firstOrNull;

  /// Unit of the stock this line goes to; null when it does not go.
  String? _stockUnit(DraftItem i) =>
      _stock ? pantryUnitFor(i, _items, _pantry) : null;

  bool _stockDoubt(DraftItem i) {
    final unit = _stockUnit(i);
    return i.qty != null && unit != null && i.stockIn(unit).needsAnswer;
  }

  bool _doubtful(DraftItem i) => i.issues.isNotEmpty || _stockDoubt(i);

  /// Only when this receipt closes the shopping itself. With a closed one
  /// chosen, what is ticked now already belongs to the next.
  List<ListItem> get _offReceipt =>
      _original != null ? const [] : tickedOffReceipt(_list, _items);

  Future<void> _editStock(DraftItem item, String unit) async {
    if (await showReceiptStockDialog(context, item, unit) && mounted) {
      setState(() {});
    }
  }

  Future<void> _edit(DraftItem item) async {
    final before = item.name;
    if (!await showReceiptItemSheet(context, item) || !mounted) return;
    // A better name may find the pantry item; a chosen link is kept.
    if (item.name != before &&
        item.link == PantryLink.none &&
        item.listItemId == null &&
        item.boughtIndex == null &&
        !item.linkChosen) {
      item.applyMatch(
          _matcher().best(item.name, totalCents: item.totalCents));
    }
    setState(() {});
  }

  Future<void> _addItem() async {
    final item = DraftItem(id: _nextItem++);
    if (!await showReceiptItemSheet(context, item) || !mounted) return;
    item.applyMatch(_matcher().best(item.name, totalCents: item.totalCents));
    setState(() => _items.add(item));
  }

  Future<void> _link(DraftItem item) async {
    final changed = await showReceiptLinkSheet(
        context,
        item,
        _matcher().rank(item.name, totalCents: item.totalCents));
    if (changed && mounted) setState(() {});
  }

  void _remove(DraftItem item) {
    final at = _items.indexOf(item);
    setState(() => _items.removeAt(at));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        content: Text('${item.name.isEmpty ? 'Item' : item.name} removido'),
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () {
            if (mounted && _step == _Step.review) {
              setState(() => _items.insert(at.clamp(0, _items.length), item));
            }
          },
        ),
      ));
  }

  Future<void> _chooseDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(now) ? now : _date,
      firstDate: DateTime(2010),
      lastDate: now,
      helpText: 'Data da compra',
    );
    if (d == null || !mounted) return;
    setState(() {
      _date = DateTime(d.year, d.month, d.day, _date.hour, _date.minute);
      _dateRead = true;
      // Another day, other candidates; an answer still in reach is kept.
      if (_replacesId == null ||
          !_candidates.any((p) => p.id == _replacesId)) {
        _suggestOriginal();
      }
    });
  }

  String? _blocker() {
    if (_sameReceipt != null) return 'Este cupom já foi salvo.';
    if (_originalGone) {
      return 'A compra da lista já foi conferida. Veja o aviso no topo.';
    }
    if (!_answered && _candidates.isNotEmpty) {
      return 'Diga se este cupom é da compra já fechada pela lista.';
    }
    if (_items.isEmpty) return 'Adicione pelo menos um item.';
    for (final i in _items) {
      if (i.name.trim().isEmpty) {
        return 'Há item sem nome. Toque nele e corrija.';
      }
      if (i.qty == null) return 'Informe a quantidade de "${i.name}".';
      if (_stockDoubt(i)) {
        return 'Diga quanto de "${i.name}" entra na despensa.';
      }
    }
    for (final l in _offReceipt) {
      if (_ticked[l.id] == null) {
        return 'Diga o que fazer com "${l.name}", marcado na lista.';
      }
    }
    for (final c in [_discount, _surcharge]) {
      if (c.text.trim().isNotEmpty && parseTypedCents(c.text) == null) {
        return 'Confira o desconto e o acréscimo.';
      }
    }
    if (_totalCents == null) return 'Informe o total do cupom.';
    return null;
  }

  Future<void> _save() async {
    if (_saved != null) return;
    final blocker = _blocker();
    if (blocker != null) {
      _say(blocker);
      return;
    }
    final doubts = _items.where(_doubtful).length;
    final diff = _expected - _totalCents!;
    if (doubts > 0 || diff != 0) {
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Salvar mesmo assim?'),
          content: Text([
            if (doubts == 1) 'Ainda há 1 item para conferir.',
            if (doubts > 1) 'Ainda há $doubts itens para conferir.',
            if (diff != 0)
              'A soma dos itens e o total do cupom têm diferença de '
                  '${formatCents(diff.abs())}.',
          ].join('\n')),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Voltar e conferir'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Salvar assim'),
            ),
          ],
        ),
      );
      // The other phone may have saved it while the dialog was open.
      if (go != true ||
          !mounted ||
          _saved != null ||
          _sameReceipt != null ||
          _originalGone) {
        return;
      }
    }

    final repo = ref.read(houseRepositoryProvider);
    final original = _original;
    final catalog = ref.read(catalogProvider).value;
    final off = _offReceipt;
    final included = [
      for (final l in off)
        if (_ticked[l.id] == _Ticked.include) l,
    ];
    final result = buildReceiptSave(
      fallbackId: _fallbackId ??= repo.newId(),
      accessKey: _key,
      market: _market.text.trim().isEmpty
          ? original?.market ?? 'Mercado não informado'
          : _market.text,
      at: _date,
      totalCents: _totalCents!,
      byName: ref.read(currentUserProvider).value?.name ?? '',
      items: _items,
      addToPantry: _stock,
      pantry: _pantry,
      list: _list,
      newId: repo.newId,
      classify: (name) => _classify(catalog, name),
      replaces: original,
      unbilled: original != null
          ? [
              for (final i in reconcile(original, _items).onlyMarked)
                if (i.pantryItemId != null &&
                    !_dropped.contains(i.pantryItemId))
                  i,
            ]
          // Same lines as closing from the list, so the stock is the same.
          : Closing(included, ref.read(pantryProvider).value).build(
              market: '',
              totalCents: 0,
              byName: '',
              at: _date,
              createInPantry: const {},
            ).purchase.items,
      unbilledListIds: [for (final l in included) l.id],
    );
    if (result.stockProducts > maxStockProducts) {
      _say('São mais de $maxStockProducts produtos diferentes para a despensa. '
          'Deixe alguns sem guardar na despensa.');
      return;
    }
    // Local first: returns at once and syncs later.
    repo.closePurchase(
      result.purchase,
      listItemIds: result.listItemIds,
      newPantryItems: result.newPantryItems,
      replaces: result.replaces,
    );
    for (final l in off) {
      if (_ticked[l.id] == _Ticked.untick) {
        repo.updateListItem(
            l, l.copyWith(checked: false, checkedByName: () => null));
      }
    }
    setState(() {
      _saved = result.purchase;
      _step = _Step.saved;
    });
  }

  ({String category, String? emoji}) _classify(Catalog? catalog, String name) {
    CatalogProduct? best;
    var score = matchThreshold;
    for (final p in catalog?.products ?? const <CatalogProduct>[]) {
      final s = matchScore(name, p.name);
      if (s >= score) {
        best = p;
        score = s;
      }
    }
    return (category: best?.category ?? 'outros', emoji: best?.emoji);
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Descartar este cupom?'),
        content: const Text('As fotos lidas e as correções serão perdidas.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Continuar aqui'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop();
  }

  // -------------------------------------------------------------------- ui

  @override
  Widget build(BuildContext context) {
    // Watched here so that they are loaded and kept alive during the flow.
    ref
      ..watch(receiptOcrProvider)
      ..watch(pantryProvider)
      ..watch(listProvider)
      ..watch(purchasesProvider)
      ..watch(currentUserProvider)
      ..watch(catalogProvider);
    final hasWork =
        _step != _Step.saved && (_pages.isNotEmpty || _items.isNotEmpty);
    return PopScope(
      canPop: !hasWork,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmLeave());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(switch (_step) {
            _Step.capture => 'Ler cupom',
            _Step.review => 'Conferir cupom',
            _Step.saved => 'Compra salva',
          }),
        ),
        body: switch (_step) {
          _Step.capture => _captureBody(),
          _Step.review => _reviewBody(),
          _Step.saved => _savedBody(),
        },
        bottomNavigationBar: _step == _Step.review
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56)),
                    onPressed: _sameReceipt != null ? null : _save,
                    child: const Text('Salvar compra'),
                  ),
                ),
              )
            : null,
      ),
    );
  }

  Widget? _duplicateNotice() {
    final saved = _sameReceipt;
    return saved == null
        ? null
        : _Notice(
            icon: Icons.block,
            error: true,
            text: 'Este cupom já foi salvo em ${_day.format(saved.at)}'
                '${saved.market.isEmpty ? '' : ' (${saved.market})'}. '
                'Não é preciso importar de novo.',
          );
  }

  Widget _qrSection() {
    final theme = Theme.of(context);
    final official = officialQueryUri(_qrRaw ?? '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_key != null && _sameReceipt == null)
          const _Notice(
            icon: Icons.verified_outlined,
            text: 'Nota identificada. Ela não será importada duas vezes.',
          ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: _button),
          onPressed: _scanQr,
          icon: const Icon(Icons.qr_code_scanner),
          label: Text(_qrKey == null
              ? 'Ler QR Code do cupom'
              : 'Ler o QR Code de novo'),
        ),
        if (official != null) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            style: TextButton.styleFrom(minimumSize: _button),
            onPressed: _openOfficial,
            icon: const Icon(Icons.open_in_new),
            label: const Text('Ver nota no site oficial'),
          ),
          Text('Abre ${official.host} no navegador.',
              textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
        ],
      ],
    );
  }

  Widget _captureBody() {
    final theme = Theme.of(context);
    final supported = ref.read(receiptOcrProvider).isSupported;
    final photos = ref.read(receiptPhotosProvider);
    final loading = _pages.any((p) => p.loading);
    final ready = _pages.any((p) => p.fragments != null);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ?_duplicateNotice(),
        if (supported) ...[
          Text('Estique o cupom e evite sombra',
              style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('Cupom comprido? Tire várias fotos, de cima para baixo, '
              'repetindo umas 3 linhas entre uma e outra. A leitura é feita '
              'no próprio celular.'),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 56)),
            onPressed: _picking ? null : () => _pick(photos.fromCamera),
            icon: const Icon(Icons.photo_camera),
            label: Text(_pages.isEmpty
                ? 'Fotografar cupom'
                : 'Faltou um pedaço? Tirar mais uma'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: _button),
            onPressed: _picking ? null : () => _pick(photos.fromGallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Escolher da galeria'),
          ),
        ] else
          const _Notice(
            icon: Icons.info_outline,
            text: 'A leitura por foto funciona só no aplicativo do celular. '
                'Aqui você pode digitar os itens.',
          ),
        for (var i = 0; i < _pages.length; i++) _pageTile(i),
        if (_pages.isNotEmpty) ...[
          const SizedBox(height: 8),
          if (loading)
            Semantics(
              liveRegion: true,
              child:
                  const Text('Lendo seu cupom…', textAlign: TextAlign.center),
            ),
          const SizedBox(height: 8),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(48, 56)),
            onPressed: loading || !ready ? null : _review,
            child: const Text('Conferir itens'),
          ),
        ],
        const SizedBox(height: 8),
        _qrSection(),
        const SizedBox(height: 8),
        TextButton.icon(
          style: TextButton.styleFrom(minimumSize: _button),
          onPressed: _typeByHand,
          icon: const Icon(Icons.keyboard_outlined),
          label: const Text('Digitar os itens'),
        ),
      ],
    );
  }

  Widget _pageTile(int i) {
    final page = _pages[i];
    return ListTile(
      key: ObjectKey(page),
      contentPadding: EdgeInsets.zero,
      minTileHeight: 72,
      leading: ExcludeSemantics(
        child: SizedBox(
            width: 48, height: 64, child: receiptThumbnail(page.path)),
      ),
      title: Text('Foto ${i + 1}'),
      subtitle: Text(page.loading
          ? 'Lendo…'
          : page.failed
              ? 'Não consegui ler esta foto. Tire outra ou digite os itens.'
              : 'Lida'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (i > 0)
            IconButton(
              tooltip: 'Mover foto ${i + 1} para cima',
              onPressed: () =>
                  setState(() => _pages.insert(i - 1, _pages.removeAt(i))),
              icon: const Icon(Icons.arrow_upward),
            ),
          IconButton(
            tooltip: 'Remover foto ${i + 1}',
            onPressed: () => setState(() => _pages.removeAt(i)),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
    );
  }

  Widget _reviewBody() {
    final theme = Theme.of(context);
    final doubts = _items.where(_doubtful).toList();
    final fine = _items.where((i) => !_doubtful(i)).toList();
    final original = _original;
    final lookalike = _lookalike;
    return Column(
      children: [
        _SumBar(sum: _expected, total: _totalCents),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ?_duplicateNotice(),
              if (_qrKey != null && _ocrKey != null && _qrKey != _ocrKey)
                const _Notice(
                  icon: Icons.warning_amber,
                  text: 'O QR Code e as fotos são de notas diferentes.',
                ),
              for (final w in _warnings)
                _Notice(icon: Icons.warning_amber, text: w),
              if (lookalike != null)
                _Notice(
                  icon: Icons.warning_amber,
                  text: 'Já existe um cupom deste dia com o mesmo total '
                      '(${lookalike.market}). Confira se não é o mesmo.',
                ),
              ..._originalQuestion(),
              if (original != null) _comparison(original),
              if (_unreadRows.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title:
                      Text('Linhas que não entendi (${_unreadRows.length})'),
                  children: [
                    for (final r in _unreadRows)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(r,
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(fontFamily: 'monospace')),
                      ),
                  ],
                ),
              if (doubts.isNotEmpty) ...[
                _title(doubts.length == 1
                    ? 'Confira este item'
                    : 'Confira estes ${doubts.length}'),
                for (final i in doubts) _itemTile(i),
              ],
              if (fine.isNotEmpty) ...[
                _title(doubts.isEmpty
                    ? 'Itens (${fine.length})'
                    : 'Demais itens (${fine.length})'),
                for (final i in fine) _itemTile(i),
              ],
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: _button),
                onPressed: _addItem,
                icon: const Icon(Icons.add),
                label: const Text('Adicionar item'),
              ),
              ..._tickedQuestion(),
              _title('Compra'),
              ..._purchaseFields(),
              if (original == null) ...[
                const SizedBox(height: 16),
                _stockSwitch(),
              ],
              const SizedBox(height: 8),
              _qrSection(),
            ],
          ),
        ),
      ],
    );
  }

  static const _another = '';

  List<Widget> _originalQuestion() {
    final candidates = _candidates;
    final original = _original;
    // Stays visible when a corrected date took it out of the usual range.
    if (original != null && !candidates.any((p) => p.id == original.id)) {
      candidates.add(original);
    }
    if (candidates.isEmpty && !_originalGone) return const [];
    String describe(Purchase p) =>
        '${p.market.isEmpty ? 'Compra' : p.market}, '
        '${formatCents(p.totalCents)}';
    final single = candidates.length == 1 ? candidates.single : null;
    return [
      if (_originalGone)
        const _Notice(
          icon: Icons.warning_amber,
          text: 'A compra da lista que você escolheu já foi conferida com '
              'outro cupom, talvez no outro celular. Veja o histórico. Se este '
              'cupom for de outra compra, escolha abaixo.',
        ),
      _title(single != null
          ? 'Este cupom é da compra ${single.market.isEmpty ? '' : 'no '
              '${single.market}, '}de ${formatCents(single.totalCents)}?'
          : candidates.isEmpty
              ? 'De qual compra é este cupom?'
              : 'Este cupom é de qual destas compras?'),
      RadioGroup<String>(
        groupValue: !_answered || _originalGone ? null : _replacesId ?? _another,
        onChanged: (v) {
          if (v != null) {
            setState(() => _answer(v == _another ? null : v));
          }
        },
        child: Column(
          children: [
            for (final p in candidates)
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                value: p.id,
                title: Text(single != null ? 'Sim' : describe(p)),
                subtitle: Text('Fechada pela lista em ${_day.format(p.at)}. '
                    'O cupom fica no lugar dela.'),
              ),
            const RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: _another,
              title: Text('É outra compra'),
              subtitle: Text('Soma o gasto e os produtos.'),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _tickedQuestion() {
    final off = _offReceipt;
    // First type the items and settle which shopping this is.
    if (off.isEmpty ||
        _items.isEmpty ||
        _originalGone ||
        (!_answered && _candidates.isNotEmpty)) {
      return const [];
    }
    Widget choices(String name, _Ticked? value, void Function(_Ticked) pick) =>
        Wrap(
          spacing: 8,
          children: [
            for (final t in _Ticked.values)
              ChoiceChip(
                label: Text(t.label, semanticsLabel: '${t.label}: $name'),
                materialTapTargetSize: MaterialTapTargetSize.padded,
                selected: value == t,
                onSelected: (_) => setState(() => pick(t)),
              ),
          ],
        );
    final all = {for (final l in off) _ticked[l.id]};
    return [
      _title('Marcados na lista, mas fora do cupom'),
      const Text('O que fazer com eles? Incluídos entram na compra sem valor. '
          'Desmarcados voltam para a lista. Os que ficarem marcados entram na '
          'próxima compra.'),
      if (off.length > 1) ...[
        const SizedBox(height: 8),
        const Text('Para todos'),
        choices('todos', all.length == 1 ? all.single : null, (t) {
          for (final l in off) {
            _ticked[l.id] = t;
          }
        }),
      ],
      for (final l in off) ...[
        const SizedBox(height: 8),
        Text('${l.name} · ${formatQty(l.qty, l.unit)}',
            style: Theme.of(context).textTheme.labelLarge),
        choices(l.name, _ticked[l.id], (t) => _ticked[l.id] = t),
        if (_stock &&
            _ticked[l.id] == _Ticked.include &&
            Closing([l], ref.read(pantryProvider).value)
                .otherMeasure
                .isNotEmpty)
          _doubt('Fica só no histórico: a despensa conta em outra medida'),
      ],
    ];
  }

  Widget _comparison(Purchase original) {
    final theme = Theme.of(context);
    final result = reconcile(original, _items);
    final strong = theme.textTheme.labelLarge;
    String amount(double? qty, String unit, int? cents) => [
          if (qty != null) formatQty(qty, unit),
          if (cents != null) formatCents(cents),
        ].join(' por ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('Lista × cupom'),
        if (_totalCents != null)
          Text('Marcado ${formatCents(original.totalCents)} · '
              'Cupom ${formatCents(_totalCents!)}'),
        if (result.isEmpty) const Text('Tudo que foi marcado está no cupom.'),
        if (result.onlyMarked.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Marcados, mas fora do cupom', style: strong),
          for (final i in result.onlyMarked)
            if (i.pantryItemId == null)
              Text('${i.name} · ${formatQty(i.qty, i.unit)}')
            else
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${i.name} · ${formatQty(i.qty, i.unit)}'),
                subtitle: Text(_dropped.contains(i.pantryItemId)
                    ? 'Vai sair da despensa'
                    : 'Manter na despensa, sem valor'),
                value: !_dropped.contains(i.pantryItemId),
                onChanged: (keep) => setState(() => keep
                    ? _dropped.remove(i.pantryItemId)
                    : _dropped.add(i.pantryItemId!)),
              ),
        ],
        if (result.different.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Quantidade ou valor diferente', style: strong),
          for (final d in result.different)
            Text('${d.marked.name}: marcado '
                '${amount(d.marked.qty, d.marked.unit, d.marked.totalCents)}, '
                'cupom ${amount(d.receiptQty, d.marked.unit, d.receiptCents)}'),
        ],
        if (result.onlyOnReceipt.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('No cupom, mas não marcados', style: strong),
          Text([
            for (final i in result.onlyOnReceipt)
              i.name.isEmpty ? 'Item sem nome' : i.name,
          ].join(', ')),
        ],
      ],
    );
  }

  Widget _stockSwitch() => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Somar os itens na despensa'),
        value: _stock,
        onChanged: (v) => setState(() => _addToPantry = v),
      );

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Semantics(
          header: true,
          child: Text(text, style: Theme.of(context).textTheme.titleMedium),
        ),
      );

  List<Widget> _purchaseFields() {
    const money = TextInputType.numberWithOptions(decimal: true);
    const gap = SizedBox(height: 16);
    void refresh(String _) => setState(() {});
    return [
      TextField(
        key: const Key('market'),
        controller: _market,
        decoration: const InputDecoration(labelText: 'Mercado'),
      ),
      const SizedBox(height: 8),
      ListTile(
        contentPadding: EdgeInsets.zero,
        minTileHeight: 56,
        leading: const Icon(Icons.event),
        title: Text(_day.format(_date)),
        subtitle: Text(_dateRead
            ? 'Data da compra. Toque para mudar.'
            : 'Data não lida no cupom: usei hoje. Toque para corrigir.'),
        onTap: _chooseDate,
      ),
      const SizedBox(height: 8),
      TextField(
        key: const Key('total'),
        controller: _total,
        keyboardType: money,
        onChanged: refresh,
        decoration: InputDecoration(
          labelText: 'Total do cupom',
          prefixText: 'R\$ ',
          errorText: _total.text.isEmpty
              ? 'Informe o total impresso no cupom'
              : _totalCents == null
                  ? 'Use um valor como 12,90'
                  : null,
        ),
      ),
      if (_total.text.isEmpty && _items.isNotEmpty && _expected > 0)
        TextButton(
          style: TextButton.styleFrom(minimumSize: _button),
          onPressed: () =>
              setState(() => _total.text = centsToText(_expected)),
          child: Text('Usar a soma dos itens (${formatCents(_expected)})'),
        ),
      gap,
      TextField(
        key: const Key('discount'),
        controller: _discount,
        keyboardType: money,
        onChanged: refresh,
        decoration: const InputDecoration(
            labelText: 'Desconto geral (opcional)', prefixText: 'R\$ '),
      ),
      gap,
      TextField(
        key: const Key('surcharge'),
        controller: _surcharge,
        keyboardType: money,
        onChanged: refresh,
        decoration: const InputDecoration(
            labelText: 'Acréscimo (opcional)', prefixText: 'R\$ '),
      ),
    ];
  }

  Widget _itemTile(DraftItem item) {
    final theme = Theme.of(context);
    final pantry = _pantryItem(item);
    final stockUnit = _stockUnit(item);
    final stock = item.qty == null || stockUnit == null
        ? null
        : item.stockIn(stockUnit);
    final listed = _list.where((l) => l.id == item.listItemId).firstOrNull;
    final name = item.name.isEmpty ? 'Item sem nome' : item.name;
    final amounts = [
      item.qty == null
          ? 'quantidade não lida'
          : formatQty(item.qty!, item.unit),
      if (item.unitPriceE4 != null) '× R\$ ${e4ToText(item.unitPriceE4)}',
    ].join(' ');
    final linkLabel = !_stock
        ? null
        : switch (item.link) {
            PantryLink.create => 'Criar na despensa: ${item.newPantryName}',
            PantryLink.existing when pantry != null =>
              'Na despensa: ${pantry.name}',
            _ => 'Escolher na despensa',
          };
    return Card(
      key: ValueKey(item.id),
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            onTap: () => _edit(item),
            title: Text(name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(amounts),
                if (item.discountCents > 0)
                  Text('Desconto: −${formatCents(item.discountCents)}'),
                if (listed != null) Text('Sai da lista: ${listed.name}'),
                for (final issue in item.issues) _doubt(issue.label),
                if (stock != null && stock.qty == null)
                  _doubt('A despensa conta em $stockUnit. Quanto entra?')
                else if (stock?.packages != null)
                  _doubt('Embalagem com várias unidades. Quanto entra na '
                      'despensa?'),
              ],
            ),
            trailing: Text(
              item.paidCents == null
                  ? 'sem valor'
                  : formatCents(item.paidCents!),
              style: theme.textTheme.titleMedium,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Wrap(
              spacing: 8,
              children: [
                if (linkLabel != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(minimumSize: _button),
                    onPressed: () => _link(item),
                    icon: Icon(item.link == PantryLink.none
                        ? Icons.link
                        : Icons.kitchen_outlined),
                    label: Text(linkLabel),
                  ),
                if (stock?.packages != null)
                  for (final v in [stock!.qty!, stock.packages!])
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: _button),
                      onPressed: () => setState(() => item
                        ..setStock(v, stockUnit!)
                        ..linkChosen = true),
                      child: Text(formatQty(v, stockUnit)),
                    )
                else if (stock != null &&
                    (stock.qty == null || stock.math != null))
                  TextButton.icon(
                    style: TextButton.styleFrom(minimumSize: _button),
                    onPressed: () => _editStock(item, stockUnit!),
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(
                      stock.math ?? 'Informar quantidade em $stockUnit',
                      semanticsLabel: stock.math == null
                          ? 'Informar quantidade de $name em $stockUnit'
                          : '${stock.math} na despensa. Mudar',
                    ),
                  ),
                if (item.issues.isNotEmpty && item.canAccept)
                  TextButton.icon(
                    style: TextButton.styleFrom(minimumSize: _button),
                    onPressed: () => setState(item.accept),
                    icon: const Icon(Icons.check),
                    label:
                        Text('Está certo', semanticsLabel: 'Está certo: $name'),
                  ),
                IconButton(
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  tooltip: 'Remover $name',
                  onPressed: () => _remove(item),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _doubt(String text) {
    final color = Theme.of(context).colorScheme.error;
    return Row(
      children: [
        Icon(Icons.warning_amber, size: 18, color: color),
        const SizedBox(width: 4),
        Expanded(child: Text(text, style: TextStyle(color: color))),
      ],
    );
  }

  Widget _savedBody() {
    final p = _saved!;
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.check_circle_outline,
                size: 72, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(
                '${p.items.length} ${p.items.length == 1 ? 'item' : 'itens'} · '
                '${formatCents(p.totalCents)}',
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 8),
            Text(p.market, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
              onPressed: () => Navigator.of(context).maybePop(p),
              child: const Text('Concluir'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SumBar extends StatelessWidget {
  const _SumBar({required this.sum, required this.total});
  final int sum;
  final int? total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final diff = total == null ? null : sum - total!;
    final ok = diff == 0;
    final color = ok ? theme.colorScheme.onSurface : theme.colorScheme.error;
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Semantics(
            liveRegion: true,
            child: Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                Text('Soma ${formatCents(sum)}'),
                Text(total == null
                    ? 'Cupom sem total'
                    : 'Cupom ${formatCents(total!)}'),
                if (diff != null)
                  Text(
                    ok ? 'Tudo bate' : 'Diferença ${formatCents(diff.abs())}',
                    style: theme.textTheme.titleSmall?.copyWith(color: color),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, this.error = false});
  final IconData icon;
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fg = error ? colors.onErrorContainer : colors.onSecondaryContainer;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: error ? colors.errorContainer : colors.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, color: fg),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: TextStyle(color: fg))),
        ],
      ),
    );
  }
}
