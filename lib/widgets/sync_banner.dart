import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/providers.dart';
import '../theme/app_theme.dart';

enum _Sync { quiet, waiting, done }

/// Strip below the title. Takes no space when everything is synced.
/// Priority: refused write, then local mode, then writes still waiting.
class SyncBanner extends ConsumerStatefulWidget {
  const SyncBanner({super.key});

  @override
  ConsumerState<SyncBanner> createState() => _SyncBannerState();
}

class _SyncBannerState extends ConsumerState<SyncBanner> {
  _Sync _sync = _Sync.quiet;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    ref.listenManual(pendingWritesProvider, fireImmediately: true, (_, next) {
      _onPending(next.value ?? false);
    });
    ref.listenManual(errorsProvider, (_, next) {
      final failure = next.value;
      if (failure != null) setState(() => _error = failure.message);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _onPending(bool pending) {
    if (pending) {
      if (_sync == _Sync.waiting) return;
      // Ordinary writes confirm quickly: only speak up after 2 s.
      _timer?.cancel();
      _timer = Timer(
        const Duration(seconds: 2),
        () => setState(() => _sync = _Sync.waiting),
      );
    } else if (_sync == _Sync.waiting) {
      setState(() => _sync = _Sync.done);
      _timer?.cancel();
      _timer = Timer(
        const Duration(seconds: 2),
        () => setState(() => _sync = _Sync.quiet),
      );
    } else if (_sync == _Sync.quiet) {
      _timer?.cancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final extra = Theme.of(context).extension<AppColors>()!;
    final localOnly = ref.watch(sessionRepositoryProvider).isLocalOnly;

    final Widget strip;
    if (_error != null) {
      strip = _Strip(
        icon: Icons.error_outline_rounded,
        text: _error!,
        color: colors.errorContainer,
        onColor: colors.onErrorContainer,
        onClose: () => setState(() => _error = null),
      );
    } else if (localOnly) {
      strip = _Strip(
        icon: Icons.phone_android_rounded,
        text: 'Salvo só neste aparelho, sem cópia na nuvem.',
        color: extra.warningContainer,
        onColor: extra.onWarningContainer,
      );
    } else {
      strip = switch (_sync) {
        _Sync.waiting => _Strip(
          icon: Icons.cloud_upload_outlined,
          text: 'Aguardando internet. Pode continuar: enviamos quando voltar.',
          color: extra.warningContainer,
          onColor: extra.onWarningContainer,
        ),
        _Sync.done => _Strip(
          icon: Icons.cloud_done_outlined,
          text: 'Tudo sincronizado',
          color: colors.primaryContainer,
          onColor: colors.onPrimaryContainer,
        ),
        _Sync.quiet => const SizedBox(width: double.infinity),
      };
    }
    if (MediaQuery.disableAnimationsOf(context)) return strip;
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: strip,
    );
  }
}

class _Strip extends StatelessWidget {
  const _Strip({
    required this.icon,
    required this.text,
    required this.color,
    required this.onColor,
    this.onClose,
  });
  final IconData icon;
  final String text;
  final Color color, onColor;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    child: Padding(
      padding: EdgeInsets.only(left: 16, right: onClose == null ? 16 : 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: onColor),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.bodyMedium!
                      .copyWith(color: onColor),
                ),
              ),
            ),
          ),
          if (onClose != null)
            IconButton(
              tooltip: 'Fechar aviso',
              color: onColor,
              icon: const Icon(Icons.close_rounded),
              onPressed: onClose,
            ),
        ],
      ),
    ),
  );
}
