import 'package:material_ui/material_ui.dart';

import '../../core/repositories.dart';

/// Runs one online action at a time, keeping its error text for the form.
/// These are the only actions of the app that wait for the network.
mixin OnlineAction<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? failure;

  /// True when [action] finished without failing.
  Future<bool> run(Future<void> Function() action) async {
    if (busy) return false;
    setState(() {
      busy = true;
      failure = null;
    });
    String? message;
    try {
      await action();
    } on AppFailure catch (e) {
      message = e.message;
    } catch (e) {
      debugPrint('$e');
      message = 'Algo não funcionou. Confira a internet e tente de novo.';
    }
    if (mounted) {
      setState(() {
        busy = false;
        failure = message;
      });
    }
    return message == null;
  }

  Widget failureText(BuildContext context) => failure == null
      ? const SizedBox.shrink()
      : Semantics(
          liveRegion: true,
          child: Row(
            children: [
              Icon(
                Icons.error_outline_rounded,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  failure!,
                  style: Theme.of(context).textTheme.bodyMedium!
                      .copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
          ),
        );
}

/// Full-width button that keeps its size while working.
class BusyButton extends StatelessWidget {
  const BusyButton({
    super.key,
    required this.busy,
    required this.label,
    required this.onPressed,
  });

  final bool busy;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: busy ? null : onPressed,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy) ...[
          const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
        ],
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    ),
  );
}
