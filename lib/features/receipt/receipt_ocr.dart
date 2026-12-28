/// Access to camera, gallery, OCR, QR code and browser, behind providers so
/// that tests (and the web) can replace them.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'receipt_ocr_stub.dart'
    if (dart.library.io) 'receipt_ocr_mlkit.dart'
    as platform;
import 'receipt_qr_screen.dart';
import 'receipt_rows.dart';

export 'receipt_ocr_stub.dart'
    if (dart.library.io) 'receipt_ocr_mlkit.dart'
    show receiptThumbnail;

abstract interface class ReceiptOcr {
  /// False on the web and desktop: the user types the items instead.
  bool get isSupported;

  /// Text found in the photo, processed on this device.
  Future<List<OcrFragment>> read(String imagePath);
  Future<void> dispose();
}

abstract interface class ReceiptPhotos {
  /// Empty when the user gives up.
  Future<List<String>> fromCamera();
  Future<List<String>> fromGallery();

  /// Photos taken right before Android closed the app to free memory.
  Future<List<String>> recover();
}

class ImagePickerPhotos implements ReceiptPhotos {
  final _picker = ImagePicker();

  @override
  Future<List<String>> fromCamera() async {
    final photo = await _picker.pickImage(source: ImageSource.camera);
    return [if (photo != null) photo.path];
  }

  @override
  Future<List<String>> fromGallery() async =>
      [for (final f in await _picker.pickMultiImage()) f.path];

  @override
  Future<List<String>> recover() async {
    try {
      final lost = await _picker.retrieveLostData();
      return [for (final f in lost.files ?? const <XFile>[]) f.path];
    } catch (_) {
      // Only Android implements it; there is nothing to recover elsewhere.
      return const [];
    }
  }
}

final receiptOcrProvider = Provider.autoDispose<ReceiptOcr>((ref) {
  final ocr = platform.createReceiptOcr();
  ref.onDispose(ocr.dispose);
  return ocr;
});

final receiptPhotosProvider =
    Provider<ReceiptPhotos>((ref) => ImagePickerPhotos());

/// Returns the raw content of an NFC-e QR code, or null when cancelled.
final receiptQrScannerProvider = Provider<Future<String?> Function(BuildContext)>(
  (ref) => (context) => Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const ReceiptQrScreen()),
      ),
);

/// Opens the browser outside the app. Callers pass only `officialQueryUri`.
final receiptUrlOpenerProvider = Provider<Future<bool> Function(Uri)>(
  (ref) => (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);
