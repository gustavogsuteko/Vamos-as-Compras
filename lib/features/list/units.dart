import '../../core/models.dart';
import 'quick_add_parser.dart';

const units = ['un', 'pct', 'cx', 'dz', 'kg', 'g', 'L', 'ml'];

const _scale = <String, (String, double)>{
  'kg': ('mass', 1000),
  'g': ('mass', 1),
  'L': ('volume', 1000),
  'ml': ('volume', 1),
};

double _round(double v) => (v * 1000).round() / 1000;

/// Null when the measures cannot be compared (kg and un, for example).
double? convertQty(double qty, String from, String to) {
  if (from == to) return qty;
  final a = _scale[from], b = _scale[to];
  if (a != null && b != null) {
    return a.$1 == b.$1 ? _round(qty * a.$2 / b.$2) : null;
  }
  if (a != null || b != null) return null;
  if (from == 'un' && to == 'dz') return _round(qty / 12);
  if (from == 'dz' && to == 'un') return qty * 12;
  if (from == 'dz' || to == 'dz') return null;
  return qty; // un, pct and cx are all "one package"
}

/// How much [item] adds to a stock measured in [stockUnit]. Uses the package
/// in the name: 2 × "Arroz 5 kg" is 10 kg. Null when it cannot be known.
double? stockQty(ListItem item, String stockUnit) {
  final direct = convertQty(item.qty, item.unit, stockUnit);
  if (direct != null) return direct;
  final pack = packOf(item.name);
  if (pack == null || _scale.containsKey(item.unit)) return null;
  return convertQty(item.qty * pack.$1, pack.$2, stockUnit);
}
