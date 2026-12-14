import 'dart:js_interop';

@JS('pazarcikScanBarcode')
external JSPromise<JSString?> _pazarcikScanBarcode();

Future<String?> openLiveCameraBarcodeScanner() async {
  try {
    final result = await _pazarcikScanBarcode().toDart;
    final code = result?.toDart.trim();
    if (code == null || code.isEmpty) return null;
    return code;
  } catch (_) {
    return null;
  }
}

bool get isLiveCameraScannerSupported => true;
