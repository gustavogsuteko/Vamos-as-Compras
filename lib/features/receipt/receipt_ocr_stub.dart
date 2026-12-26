import 'package:material_ui/material_ui.dart';

import 'receipt_ocr.dart';
import 'receipt_rows.dart';

ReceiptOcr createReceiptOcr() => const _UnsupportedOcr();

Widget receiptThumbnail(String path) => const Icon(Icons.receipt_long);

class _UnsupportedOcr implements ReceiptOcr {
  const _UnsupportedOcr();
  @override
  bool get isSupported => false;
  @override
  Future<List<OcrFragment>> read(String imagePath) =>
      throw UnsupportedError('OCR não disponível nesta plataforma.');
  @override
  Future<void> dispose() async {}
}
