import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../widgets/widgets.dart';
import '../prices/product_image_service.dart';

typedef ItemPhoto = ({String url, String? credit});

/// Current picture plus "Buscar foto". Searches ONLY on tap: the product name
/// leaves the device then, and the service limits how often it can be asked.
class PhotoPicker extends ConsumerStatefulWidget {
  const PhotoPicker({
    super.key,
    required this.name,
    required this.emoji,
    required this.photo,
    required this.onChanged,
  });

  final String name;
  final String? emoji;
  final ItemPhoto? photo;

  /// Null goes back to the emoji.
  final ValueChanged<ItemPhoto?> onChanged;

  @override
  ConsumerState<PhotoPicker> createState() => _PhotoPickerState();
}

class _PhotoPickerState extends ConsumerState<PhotoPicker> {
  bool _searching = false;
  List<ProductImage>? _found;
  bool _unavailable = false;

  @override
  void didUpdateWidget(PhotoPicker old) {
    super.didUpdateWidget(old);
    // Options of another product must not stay on screen.
    if (old.name != widget.name) {
      _found = null;
      _unavailable = false;
    }
  }

  Future<void> _search() async {
    final name = widget.name;
    setState(() {
      _searching = true;
      _found = null;
      _unavailable = false;
    });
    List<ProductImage>? found;
    try {
      found = await ref.read(productImageServiceProvider).search(name);
    } on ProductImagesUnavailable {
      // Shown below.
    }
    if (!mounted) return;
    setState(() {
      _searching = false;
      if (widget.name == name) {
        _found = found;
        _unavailable = found == null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final found = _found;
    final photo = widget.photo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ProductAvatar(
              name: widget.name,
              emoji: widget.emoji,
              imageUrl: photo?.url,
              size: 56,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _searching || widget.name.isEmpty
                        ? null
                        : _search,
                    icon: const Icon(Icons.image_search_rounded),
                    label: Text(_searching ? 'Buscando…' : 'Buscar foto'),
                  ),
                  if (photo != null)
                    TextButton(
                      onPressed: () => widget.onChanged(null),
                      child: const Text('Tirar foto do item'),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          photo?.credit ??
              'A busca envia só o nome do produto ao Open Food Facts.',
          style: theme.textTheme.bodySmall,
        ),
        if (_unavailable)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: const Text(
                'O site de fotos não respondeu agora. Tente mais tarde.',
              ),
            ),
          ),
        if (found != null && found.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                photo != null
                    ? 'Não achei outra foto. A atual continua.'
                    : widget.emoji != null
                    ? 'Não achei foto agora. O emoji continua.'
                    : 'Não achei foto agora. A inicial do nome continua.',
              ),
            ),
          ),
        if (found != null && found.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final image in found.take(6))
                  Semantics(
                    button: true,
                    selected: image.url == photo?.url,
                    label: 'Usar foto: ${image.productName}',
                    excludeSemantics: true,
                    onTap: () => _choose(image),
                    child: Tooltip(
                      message: image.productName,
                      child: InkWell(
                        key: ValueKey(image.url),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _choose(image),
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              width: 3,
                              color: image.url == photo?.url
                                  ? theme.colorScheme.primary
                                  : Colors.transparent,
                            ),
                          ),
                          child: ProductAvatar(
                            name: image.productName,
                            emoji: widget.emoji,
                            imageUrl: image.url,
                            size: 80,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  void _choose(ProductImage image) =>
      widget.onChanged((url: image.url, credit: image.credit));
}
