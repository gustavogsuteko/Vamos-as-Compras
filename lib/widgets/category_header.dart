import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';

const _icons = <String, IconData>{
  'hortifruti': Icons.eco_rounded,
  'carnes': Icons.set_meal_rounded,
  'frios': Icons.egg_alt_rounded,
  'padaria': Icons.bakery_dining_rounded,
  'mercearia': Icons.rice_bowl_rounded,
  'bebidas': Icons.local_cafe_rounded,
  'congelados': Icons.ac_unit_rounded,
  'limpeza': Icons.cleaning_services_rounded,
  'higiene': Icons.soap_rounded,
  'pet': Icons.pets_rounded,
};

/// Aisle title. [category] is a key of `categories` (lib/core/catalog.dart).
/// Opaque, so it can be pinned above a scrolling list.
class CategoryHeader extends StatelessWidget {
  const CategoryHeader({super.key, required this.category, this.trailing});

  final String category;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return MergeSemantics(
      child: Semantics(
        header: true,
        child: ColoredBox(
          color: colors.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            // The trailing text goes to a second line when it does not fit.
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _icons[category] ?? Icons.shopping_basket_rounded,
                        size: 20,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          categories[category] ?? category,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  if (trailing != null)
                    Text(trailing!, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
