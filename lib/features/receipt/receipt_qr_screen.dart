import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'access_key.dart';

/// Full screen reader that only accepts the QR code of an NFC-e.
class ReceiptQrScreen extends StatefulWidget {
  const ReceiptQrScreen({super.key});

  @override
  State<ReceiptQrScreen> createState() => _ReceiptQrScreenState();
}

class _ReceiptQrScreenState extends State<ReceiptQrScreen> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    // The NFC-e code is dense: the Android default (640x480) is too little.
    cameraResolution: const Size(1920, 1080),
  );
  bool _done = false, _wrongCode = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done || !mounted) return;
    for (final code in capture.barcodes) {
      final raw = code.rawValue;
      if (raw == null) continue;
      if (extractAccessKey(raw) != null) {
        _done = true;
        Navigator.of(context).pop(raw);
        return;
      }
      if (!_wrongCode) setState(() => _wrongCode = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('QR Code do cupom'),
        actions: [
          IconButton(
            tooltip: 'Ligar ou desligar a lanterna',
            icon: const Icon(Icons.flashlight_on),
            onPressed: _controller.toggleTorch,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
              errorBuilder: (context, error) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    error.errorCode == MobileScannerErrorCode.permissionDenied
                        ? 'Sem acesso à câmera. Libere a câmera nos ajustes '
                            'do celular ou continue sem o QR Code.'
                        : 'Não consegui abrir a câmera. Você pode continuar '
                            'sem o QR Code.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _wrongCode
                      ? 'Este QR Code não é de um cupom fiscal. Procure o que '
                          'fica perto da chave de acesso.'
                      : 'Aponte para o QR Code impresso no cupom.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
