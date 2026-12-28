import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

typedef SetAwake = Future<void> Function(bool on);

/// Talks to the phone. Replace it in tests.
final setAwakeProvider = Provider<SetAwake>(
  (ref) =>
      (on) => WakelockPlus.toggle(enable: on),
);

/// Keeps the screen on only while [child] is really in front: not in
/// background, not under another screen (sheets do not count) and not after
/// leaving. Without plugin support, the phone simply sleeps as usual.
class KeepAwake extends ConsumerStatefulWidget {
  const KeepAwake({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<KeepAwake> createState() => _KeepAwakeState();
}

class _KeepAwakeState extends ConsumerState<KeepAwake>
    with WidgetsBindingObserver {
  /// Read once: `ref` is not available in dispose.
  late final SetAwake _set;
  bool _covered = false;
  bool _background = false;
  bool _on = false;

  /// One call at a time, in order, so that "off" is always the last word.
  Future<void> _queue = Future.value();

  @override
  void initState() {
    super.initState();
    _set = ref.read(setAwakeProvider);
    WidgetsBinding.instance.addObserver(this);
    _background = _isBackground(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Flutter turns tickers off for a screen fully covered by another.
    _covered = !TickerMode.valuesOf(context).enabled;
    _update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _background = _isBackground(state);
    _update();
  }

  /// "Inactive" is not background: it is a call banner or the control center.
  static bool _isBackground(AppLifecycleState? s) =>
      s == AppLifecycleState.hidden ||
      s == AppLifecycleState.paused ||
      s == AppLifecycleState.detached;

  void _update() => _turn(!_covered && !_background);

  void _turn(bool on) {
    if (on == _on) return;
    _on = on;
    _queue = _queue.then((_) async {
      try {
        await _set(on);
      } catch (e) {
        debugPrint('Tela ligada: $e');
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _turn(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
