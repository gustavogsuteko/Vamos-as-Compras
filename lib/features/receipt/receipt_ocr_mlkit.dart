import 'dart:io';
import 'dart:math' as math;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:material_ui/material_ui.dart';

import 'receipt_ocr.dart';
import 'receipt_rows.dart';

ReceiptOcr createReceiptOcr() => MlKitReceiptOcr();

Widget receiptThumbnail(String path) => Image.file(
      File(path),
      cacheWidth: 160,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const Icon(Icons.receipt_long),
    );

/// On-device recognition: the photo is not sent anywhere.
class MlKitReceiptOcr implements ReceiptOcr {
  TextRecognizer? _recognizer;

  @override
  bool get isSupported => Platform.isAndroid || Platform.isIOS;

  @override
  Future<List<OcrFragment>> read(String imagePath) async {
    final recognizer = _recognizer ??= TextRecognizer();
    final text = await recognizer.processImage(
      InputImage.fromFilePath(imagePath),
    );
    return [
      for (final block in text.blocks)
        for (final line in block.lines) fragmentFromLine(line),
    ];
  }

  @override
  Future<void> dispose() async => _recognizer?.close();
}

/// Uses the corner points (clockwise from the top left of the text), which
/// follow the tilt; the bounding box does not.
OcrFragment fragmentFromLine(TextLine line) {
  final p = line.cornerPoints;
  final box = line.boundingBox;
  if (p.length == 4) {
    final dx = (p[1].x - p[0].x + p[2].x - p[3].x) / 2;
    final dy = (p[1].y - p[0].y + p[2].y - p[3].y) / 2;
    final width = math.sqrt(dx * dx + dy * dy);
    final height = (p[0].distanceTo(p[3]) + p[1].distanceTo(p[2])) / 2;
    if (width > 0 && height > 0) {
      return OcrFragment.oriented(
        line.text,
        cx: (p[0].x + p[1].x + p[2].x + p[3].x) / 4,
        cy: (p[0].y + p[1].y + p[2].y + p[3].y) / 4,
        width: width,
        height: height,
        angle: math.atan2(dy, dx),
      );
    }
  }
  return OcrFragment(
    line.text,
    left: box.left,
    top: box.top,
    right: box.right,
    bottom: box.bottom,
  );
}
