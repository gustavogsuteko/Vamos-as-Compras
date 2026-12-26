import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

/// Product picture with a fixed size: the emoji (or initial) is always there,
/// and the photo fades in over it when it is available. Decorative: the row
/// that uses it must say the product's name.
class ProductAvatar extends StatelessWidget {
  const ProductAvatar({
    super.key,
    required this.name,
    this.emoji,
    this.imageUrl,
    this.size = 44,
  });

  final String name;
  final String? emoji, imageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasEmoji = emoji != null && emoji!.isNotEmpty;
    final trimmed = name.trim();
    final symbol = hasEmoji
        ? emoji!
        : trimmed.isEmpty
        ? '?'
        : trimmed.characters.first.toUpperCase();
    final fallback = ColoredBox(
      color: hasEmoji ? colors.surfaceContainerHigh : colors.secondaryContainer,
      child: Center(
        child: Text(
          symbol,
          // It is a picture, not reading text: it must stay inside the frame.
          textScaler: TextScaler.noScaling,
          style: Theme.of(context).textTheme.titleLarge!.copyWith(
            fontSize: size * (hasEmoji ? .55 : .45),
            height: 1.2,
            color: hasEmoji ? null : colors.onSecondaryContainer,
          ),
        ),
      ),
    );
    final url = imageUrl;
    final fade = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: url == null || url.isEmpty
              ? fallback
              : CachedNetworkImage(
                  imageUrl: url,
                  // Wikimedia and Open Food Facts require an identified client.
                  httpHeaders: const {'User-Agent': 'VamosAsCompras/0.1'},
                  fit: BoxFit.cover,
                  memCacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                      .ceil(),
                  fadeInDuration: fade,
                  fadeOutDuration: fade,
                  placeholder: (_, _) => fallback,
                  errorWidget: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}
