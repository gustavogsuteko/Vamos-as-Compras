/// Rebuilds the visual rows of a receipt from OCR fragments, and joins photos
/// of the same long receipt. Pure Dart, so it is testable without a device.
library;

import 'dart:math' as math;

/// A piece of text with its position, in image pixels (y grows downwards).
class OcrFragment {
  /// From an axis-aligned rectangle.
  const OcrFragment(
    this.text, {
    required double left,
    required double top,
    required double right,
    required double bottom,
    this.angle,
  })  : cx = (left + right) / 2,
        cy = (top + bottom) / 2,
        width = right - left,
        height = bottom - top;

  /// From an oriented box: sizes measured along the text.
  const OcrFragment.oriented(
    this.text, {
    required this.cx,
    required this.cy,
    required this.width,
    required this.height,
    required this.angle,
  });

  final String text;
  final double cx, cy, width, height;

  /// Text direction in radians, when the OCR engine informs it.
  final double? angle;
}

/// One visual row of the receipt.
class ReceiptRow {
  const ReceiptRow(this.text, {this.possibleDuplicate = false});
  final String text;

  /// May be the same row photographed twice; kept because we are not sure.
  final bool possibleDuplicate;

  @override
  String toString() => text;
}

double _median(List<double> v) {
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

class _Placed {
  _Placed(this.f, double angle)
      : x = f.cx * math.cos(angle) + f.cy * math.sin(angle),
        y = -f.cx * math.sin(angle) + f.cy * math.cos(angle);
  final OcrFragment f;
  final double x;
  double y;
  double get left => x - f.width / 2;
  double get right => x + f.width / 2;
}

/// Groups fragments into rows, top to bottom, left to right. Tolerates
/// fragments in any order and a tilted photo.
List<String> buildRows(List<OcrFragment> fragments) {
  final frags = [
    for (final f in fragments)
      if (f.text.trim().isNotEmpty) f,
  ];
  if (frags.isEmpty) return const [];

  // Coarse angle: median of what the engine reported, by text width.
  final angled = [for (final f in frags) if (f.angle != null) f];
  var angle = 0.0;
  if (angled.isNotEmpty) {
    angled.sort((a, b) => b.width.compareTo(a.width));
    angle = _median([
      for (final f in angled.take(math.max(5, angled.length ~/ 3))) f.angle!,
    ]);
  }
  final placed = [for (final f in frags) _Placed(f, angle)];
  final lineHeight = math.max(1.0, _median([for (final f in frags) f.height]));

  // Fine slope: the one that aligns the most side-by-side fragments. With no
  // angle from the engine the search is wider; ties prefer the least tilt.
  final range = angled.isEmpty ? 0.10 : 0.025;
  var bestSlope = 0.0, bestScore = -1.0;
  for (var step = 0; step <= 40; step++) {
    for (final sign in step == 0 ? const [1] : const [1, -1]) {
      final slope = sign * range * step / 40;
      var score = 0.0;
      for (var i = 0; i < placed.length; i++) {
        for (var j = i + 1; j < placed.length; j++) {
          final a = placed[i], b = placed[j];
          if (a.left < b.right && b.left < a.right) continue;
          final dy = ((a.y - b.y) - slope * (a.x - b.x)).abs() / lineHeight;
          if (dy < 0.3) score += 1 - dy;
        }
      }
      if (score > bestScore + 0.5) {
        bestScore = score;
        bestSlope = slope;
      }
    }
  }
  for (final p in placed) {
    p.y -= bestSlope * p.x;
  }

  placed.sort((a, b) => a.y.compareTo(b.y));
  final rows = <List<_Placed>>[];
  for (final p in placed) {
    List<_Placed>? target;
    var bestDy = 0.5 * lineHeight;
    for (final row in rows.reversed.take(3)) {
      final mean = row.fold(0.0, (s, e) => s + e.y) / row.length;
      final dy = (p.y - mean).abs();
      final overlaps = row.any((e) {
        final common =
            math.min(e.right, p.right) - math.max(e.left, p.left);
        return common > 0.3 * math.min(e.f.width, p.f.width);
      });
      if (dy < bestDy && !overlaps) {
        bestDy = dy;
        target = row;
      }
    }
    if (target == null) {
      rows.add([p]);
    } else {
      target.add(p);
    }
  }
  rows.sort((a, b) => a.first.y.compareTo(b.first.y));
  return [
    for (final row in rows)
      (row..sort((a, b) => a.left.compareTo(b.left)))
          .map((p) => p.f.text.trim())
          .join(' ')
          .replaceAll(RegExp(r'\s+'), ' '),
  ];
}

class MergedPages {
  const MergedPages(this.rows, this.warnings);
  final List<ReceiptRow> rows;
  final List<String> warnings;
}

String _key(String s) => s
    .toUpperCase()
    .replaceAll(RegExp(r'[\s.,;:]'), '')
    .replaceAll('O', '0')
    .replaceAll(RegExp(r'[IL|]'), '1');

double _similarity(String a, String b) {
  if (a == b) return 1;
  if (a.isEmpty || b.isEmpty) return 0;
  return 1 - levenshtein(a, b) / math.max(a.length, b.length);
}

int levenshtein(String a, String b) {
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, i);
    for (var j = 1; j <= b.length; j++) {
      cur[j] = math.min(
        math.min(cur[j - 1] + 1, prev[j] + 1),
        prev[j - 1] + (a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1),
      );
    }
    prev = cur;
  }
  return prev[b.length];
}

/// Sequence number printed before the product code ("003 789...").
final _sequence = RegExp(r'^(\d{3})\s+(?=\d{3,14}\s)');
final _hasMoney = RegExp(r'\d[.,]\d{2}(?!\d)');

/// Joins photos taken top to bottom. Repeated rows are only dropped with
/// strong evidence; otherwise both stay and are flagged for the user.
MergedPages mergePages(List<List<String>> pages) {
  final warnings = <String>[];
  final nonEmpty = [for (final p in pages) if (p.isNotEmpty) p];
  if (nonEmpty.isEmpty) return const MergedPages([], []);
  final out = [for (final r in nonEmpty.first) ReceiptRow(r)];

  for (var n = 1; n < nonEmpty.length; n++) {
    final a = [for (final r in out) r.text], b = nonEmpty[n];
    int? sure, unsure;
    for (var start = 0; start < a.length; start++) {
      final len = math.min(a.length - start, b.length);
      // The first photo must end inside the second, unless b is contained.
      var identical = 0, similar = 0, sequences = 0, broken = false;
      final distinct = <String>{};
      for (var i = 0; i < len; i++) {
        final ra = a[start + i], rb = b[i];
        final sa = _sequence.firstMatch(ra)?[1];
        final sb = _sequence.firstMatch(rb)?[1];
        final ka = _key(ra), kb = _key(rb);
        final sameSequence = sa == null || sb == null || sa == sb;
        if (sameSequence && ka == kb) {
          identical++;
          distinct.add(ka);
          if (sa != null && sa == sb) sequences++;
        } else if (sameSequence && _similarity(ka, kb) >= 0.85) {
          similar++;
        } else if (i != 0 && i != len - 1) {
          // Only the rows at the edge of a photo may be cut in half.
          broken = true;
          break;
        }
      }
      if (broken || identical == 0) continue;
      final edges = len - identical - similar;
      if (edges > identical) continue;
      if (sequences >= 1 || (distinct.length >= 4 && identical > similar)) {
        sure = start;
        break;
      }
      if (distinct.any((k) => k.length >= 6)) unsure ??= start;
    }

    if (sure != null) {
      final len = math.min(a.length - sure, b.length);
      for (var i = 0; i < len; i++) {
        final ra = a[sure + i], rb = b[i];
        // At a cut edge, keep the more complete reading of the row.
        final better = i == 0
            ? false
            : i == len - 1
                ? rb.length > ra.length
                : !_hasMoney.hasMatch(ra) && _hasMoney.hasMatch(rb);
        if (better) out[sure + i] = ReceiptRow(rb);
      }
      out.addAll([for (final r in b.skip(len)) ReceiptRow(r)]);
      warnings.add('$len linhas repetidas entre as fotos $n e ${n + 1} '
          'foram contadas uma vez só.');
    } else if (unsure != null) {
      final len = math.min(a.length - unsure, b.length);
      for (var i = 0; i < b.length; i++) {
        out.add(ReceiptRow(b[i], possibleDuplicate: i < len));
      }
      warnings.add('As fotos $n e ${n + 1} têm linhas parecidas. Mantive as '
          'duas: confira se algum item ficou repetido.');
    } else {
      out.addAll([for (final r in b) ReceiptRow(r)]);
      warnings.add('Não encontrei a emenda entre as fotos $n e ${n + 1}. '
          'Confira se faltou algum item.');
    }
  }
  return MergedPages(out, warnings);
}
