import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Shows messages in the tab now on screen, above its bottom bar. For screens
/// opened over the tabs that close themselves and then have something to say.
class TabMessenger {
  GlobalKey<ScaffoldMessengerState>? _tab;

  void attach(GlobalKey<ScaffoldMessengerState> tab) => _tab = tab;

  void show(String message) => _tab?.currentState
    ?..removeCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

final tabMessengerProvider = Provider((_) => TabMessenger());
