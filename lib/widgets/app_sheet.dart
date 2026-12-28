import 'package:material_ui/material_ui.dart';

/// Bottom sheet with drag handle, title and a visible "Fechar" button. Grows
/// with its content up to 90% of the screen and stays above the keyboard.
///
/// By default the content is padded (16 at the sides) and scrolls by itself,
/// so return a `Column(mainAxisSize: MainAxisSize.min)`. When the content is
/// its own scroll view (`ListView`), pass `scrollable: false`.
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  bool scrollable = true,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Duration(milliseconds: 280),
          reverseDuration: Duration(milliseconds: 200),
        ),
  builder: (context) => _AppSheet(
    title: title,
    scrollable: scrollable,
    child: Builder(builder: builder),
  ),
);

class _AppSheet extends StatelessWidget {
  const _AppSheet({
    required this.title,
    required this.scrollable,
    required this.child,
  });

  final String title;
  final bool scrollable;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.fromLTRB(16, 8, 16, 16);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .9 - 48,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Fechar',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: scrollable
                    ? SingleChildScrollView(padding: padding, child: child)
                    : Padding(padding: padding, child: child),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
