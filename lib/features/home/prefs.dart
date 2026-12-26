import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferences of this phone only (they are not shared with the house).
@immutable
class Prefs {
  const Prefs({
    this.themeMode = ThemeMode.system,
    this.askPrice = true,
    this.market = '',
  });

  final ThemeMode themeMode;

  /// Open the price keypad when an item is checked.
  final bool askPrice;

  /// Last market chosen.
  final String market;
}

final prefsProvider = NotifierProvider<PrefsNotifier, Prefs>(PrefsNotifier.new);

class PrefsNotifier extends Notifier<Prefs> {
  static const _theme = 'prefs.theme';
  static const _askPrice = 'prefs.askPrice';
  static const _market = 'prefs.market';
  bool _touched = false;

  @override
  Prefs build() {
    _load();
    return const Prefs();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (_touched || !ref.mounted) return;
      state = Prefs(
        themeMode:
            ThemeMode.values.asNameMap()[p.getString(_theme)] ??
            ThemeMode.system,
        askPrice: p.getBool(_askPrice) ?? true,
        market: p.getString(_market) ?? '',
      );
    } catch (e) {
      debugPrint('Prefs: $e'); // Defaults are fine.
    }
  }

  Future<void> change({
    ThemeMode? themeMode,
    bool? askPrice,
    String? market,
  }) async {
    _touched = true;
    final s = state = Prefs(
      themeMode: themeMode ?? state.themeMode,
      askPrice: askPrice ?? state.askPrice,
      market: market ?? state.market,
    );
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_theme, s.themeMode.name);
      await p.setBool(_askPrice, s.askPrice);
      await p.setString(_market, s.market);
    } catch (e) {
      debugPrint('Prefs: $e');
    }
  }
}
