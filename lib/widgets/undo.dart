import 'package:material_ui/material_ui.dart';

/// Shows [message] with a "Desfazer" action for 6 s, replacing any previous
/// one. [onUndo] must apply the inverse operation, never restore an old copy.
///
/// From inside a sheet, close the sheet first or it will cover the message.
void showUndo(BuildContext context, String message, VoidCallback onUndo) {
  ScaffoldMessenger.of(context)
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 6),
        // With a screen reader the message waits for the person.
        persist: MediaQuery.accessibleNavigationOf(context),
        action: SnackBarAction(label: 'Desfazer', onPressed: onUndo),
      ),
    );
}
