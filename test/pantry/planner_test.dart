import 'package:flutter_test/flutter_test.dart';
import 'package:vamos_as_compras/core/models.dart';
import 'package:vamos_as_compras/core/planner.dart';

final now = DateTime(2026, 12, 26, 12);
DateTime ago(num days) =>
    now.subtract(Duration(minutes: (days * Duration.minutesPerDay).round()));

PantryItem item({
  double qty = 1,
  double min = 2,
  double target = 4,
  String unit = 'un',
  String name = 'Café',
}) => PantryItem(
  id: 'a',
  name: name,
  qty: qty,
  minQty: min,
  targetQty: target,
  unit: unit,
);

var _seq = 0;
Movement mov(
  num daysAgo,
  double delta, [
  MovementType type = MovementType.withdrawal,
]) => Movement(
  id: 'm${_seq++}',
  pantryItemId: 'a',
  itemName: 'Café',
  delta: delta,
  type: type,
  byUid: 'u',
  byName: 'Ana',
  at: ago(daysAgo),
);

ListItem line(
  double qty, {
  String? pantryId,
  String name = 'Café',
  String unit = 'un',
}) => ListItem(
  id: 'l',
  name: name,
  qty: qty,
  unit: unit,
  pantryItemId: pantryId,
  createdAt: now,
);

Purchase shopping(num daysAgo, {int lines = 10}) => Purchase(
  id: 'p$daysAgo',
  market: 'Condor',
  at: ago(daysAgo),
  items: [
    for (var i = 0; i < lines; i++)
      PurchaseItem(name: 'x$i', qty: 1, unit: 'un'),
  ],
  totalCents: 1000,
  source: PurchaseSource.list,
  byName: 'Ana',
);

List<PurchaseSuggestion> suggest(
  PantryItem i, {
  List<Movement> movements = const [],
  List<ListItem> list = const [],
  List<Purchase> purchases = const [],
}) => suggestPurchases(
  pantry: [i],
  movements: movements,
  purchases: purchases,
  list: list,
  now: now,
);

Consumption use(PantryItem i, List<Movement> m) =>
    consumptionByItem(pantry: [i], movements: m, now: now)['a']!;

void main() {
  group('sem histórico', () {
    test('usa mínimo e meta e diz que não há histórico', () {
      final s = suggest(item()).single;
      expect(s.qty, 3);
      expect(s.consumption.perDay, isNull);
      expect(s.consumption.daysLeft, isNull);
      expect(s.reason, contains('Resta 1 un, mínimo 2'));
      expect(s.reason, contains('Sem histórico'));
      expect(s.reason, isNot(contains('durar')));
    });

    test('acima do mínimo não sugere', () {
      expect(suggest(item(qty: 3)), isEmpty);
    });

    test('mínimo igual à meta ainda sugere uma unidade', () {
      expect(suggest(item(qty: 1, min: 1, target: 1)).single.qty, 1);
    });

    test('mínimo e meta zero: não repor', () {
      expect(suggest(item(qty: 0, min: 0, target: 0)), isEmpty);
    });

    test(
      'estoque negativo (retiradas simultâneas offline) conta como zero',
      () {
        final s = suggest(item(qty: -1)).single;
        expect(s.qty, 4);
        expect(s.reason, startsWith('Acabou'));
      },
    );
  });

  group('pouco histórico', () {
    test('menos de 3 dias com retirada não gera previsão', () {
      final m = [mov(30, 6, MovementType.purchase), mov(20, -1), mov(5, -1)];
      expect(use(item(), m).perDay, isNull);
      final s = suggest(item(), movements: m).single;
      expect(s.qty, 3);
      expect(s.reason, contains('Pouco histórico'));
    });

    test('muitas retiradas em menos de 14 dias não geram previsão', () {
      final m = [for (var d = 13; d >= 1; d--) mov(d, -1)];
      expect(use(item(), m).perDay, isNull);
    });

    test('várias retiradas no mesmo dia contam como um dia', () {
      final m = [
        mov(30, 6, MovementType.purchase),
        mov(20, -1), mov(20, -1), mov(20, -1), //
      ];
      expect(use(item(), m).withdrawalDays, 1);
      expect(use(item(), m).perDay, isNull);
    });
  });

  group('previsão', () {
    test('média = retirado ÷ dias observados', () {
      final m = [
        mov(30, 6, MovementType.purchase),
        mov(20, -1), mov(10, -1), mov(1, -1), //
      ];
      final c = use(item(qty: 2), m);
      expect(c.perDay, closeTo(0.1, 1e-9));
      expect(c.daysLeft, closeTo(20, 1e-6));
    });

    test('consumo irregular: lotes diferentes e pausas', () {
      final m = [
        mov(60, 20, MovementType.purchase),
        mov(55, -1), mov(54, -5), mov(20, -2), mov(3, -4), //
      ];
      final c = use(item(qty: 2), m);
      expect(c.perDay, closeTo(12 / 60, 1e-9));
      final s = suggest(item(qty: 2), movements: m).single;
      expect(s.qty, 4, reason: '0,2/dia × 30 dias − 2 em casa');
      expect(s.reason, contains('Deve durar cerca de'));
      expect(s.reason, contains('6 un por mês'));
    });

    test('ajuste de contagem não é consumo', () {
      final m = [
        mov(30, 9, MovementType.purchase),
        mov(20, -1), mov(10, -1), mov(5, -1), //
        mov(4, -5, MovementType.adjustment),
      ];
      expect(use(item(), m).perDay, closeTo(0.1, 1e-9));
    });

    test('retirada desfeita não conta', () {
      final m = [
        mov(30, 9, MovementType.purchase),
        mov(20, -1), mov(10, -1), mov(5, -3), mov(4.9, 3), //
      ];
      final c = use(item(), m);
      expect(c.withdrawalDays, 2);
      expect(c.perDay, isNull);
    });

    test('histórico que abre com retirada não infla a média', () {
      final m = [mov(20, -1), mov(10, -1), mov(0, -1)];
      expect(use(item(), m).perDay, closeTo(0.1, 1e-9));
    });

    test('só os últimos 90 dias entram', () {
      final m = [
        mov(200, -50), mov(80, -3), mov(50, -3), mov(10, -3), //
      ];
      expect(use(item(), m).perDay, closeTo(0.1, 1e-9));
    });

    test('acaba logo: sugere mesmo acima do mínimo', () {
      final m = [
        mov(30, 40, MovementType.purchase),
        mov(20, -10), mov(10, -10), mov(1, -10), //
      ];
      final s = suggest(item(qty: 5), movements: m).single;
      expect(s.qty, 25);
      expect(s.reason, startsWith('Resta 5 un. Deve durar cerca de 5 dias'));
    });

    test('perto da compra do mês, inclui o que não dura até a seguinte', () {
      final m = [
        mov(30, 6, MovementType.purchase),
        mov(20, -1), mov(10, -1), mov(1, -1), //
      ];
      final i = item(qty: 2, min: 1);
      expect(suggest(i, movements: m), isEmpty);
      final due = [shopping(88), shopping(58), shopping(28)];
      expect(suggest(i, movements: m, purchases: due), hasLength(1));
    });
  });

  group('já na lista', () {
    test('desconta o que está vinculado', () {
      final s = suggest(item(), list: [line(1, pantryId: 'a')]).single;
      expect(s.qty, 2);
      expect(s.reason, contains('Já há 1 un na lista'));
    });

    test('desconta o digitado à mão com o mesmo nome', () {
      expect(suggest(item(), list: [line(3, name: ' cafe ')]), isEmpty);
    });

    test('item vinculado a outro produto não desconta', () {
      expect(suggest(item(), list: [line(3, pantryId: 'b')]).single.qty, 3);
    });

    test('unidade diferente: já cuidaram, não sugere', () {
      expect(suggest(item(), list: [line(1, unit: 'kg')]), isEmpty);
    });
  });

  group('arredondamento', () {
    test('unidade inteira sobe; kg e L permitem fração', () {
      expect(suggest(item(qty: 0.5)).single.qty, 4);
      expect(suggest(item(qty: 0.5, unit: 'kg')).single.qty, 3.5);
      expect(roundUpForUnit(1.21, 'L'), closeTo(1.3, 1e-9));
      expect(roundUpForUnit(3.0000000001, 'un'), 3);
    });
  });

  group('ritmo de compras', () {
    test('sem 3 compras grandes assume 30 dias', () {
      final c = shoppingCycle([shopping(3), shopping(2, lines: 1)], now);
      expect(c.cycleDays, 30);
      expect(c.daysToNext, isNull);
    });

    test('mediana entre compras, ignorando as pequenas', () {
      final c = shoppingCycle([
        shopping(35),
        shopping(20),
        shopping(5),
        shopping(1, lines: 2),
      ], now);
      expect(c.cycleDays, 15);
      expect(c.daysToNext, 10);
    });
  });

  test('par desfeito marca os dois lados uma vez só', () {
    final a = mov(3, -1), b = mov(2, -1), undo = mov(1, 1);
    expect(undoneMovementIds([undo, b, a]), {b.id, undo.id});
  });
}
