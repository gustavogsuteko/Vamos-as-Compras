import 'dart:js_interop';

@JS('location.reload')
external void _reload();

/// Firestore cannot be used again on the same page after being terminated.
void reloadPage() => _reload();
