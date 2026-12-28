import 'package:material_ui/material_ui.dart';

/// Colors that Material's [ColorScheme] does not have.
/// `Theme.of(context).extension<AppColors>()!`
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.warning,
    required this.onWarning,
    required this.warningContainer,
    required this.onWarningContainer,
  });

  final Color warning, onWarning, warningContainer, onWarningContainer;

  static const light = AppColors(
    warning: Color(0xFF7A5600),
    onWarning: Color(0xFFFFFFFF),
    warningContainer: Color(0xFFFFE7A8),
    onWarningContainer: Color(0xFF3B2900),
  );
  static const dark = AppColors(
    warning: Color(0xFFF2C14E),
    onWarning: Color(0xFF3B2900),
    warningContainer: Color(0xFF5A4000),
    onWarningContainer: Color(0xFFFFE7A8),
  );

  @override
  AppColors copyWith({
    Color? warning,
    Color? onWarning,
    Color? warningContainer,
    Color? onWarningContainer,
  }) => AppColors(
    warning: warning ?? this.warning,
    onWarning: onWarning ?? this.onWarning,
    warningContainer: warningContainer ?? this.warningContainer,
    onWarningContainer: onWarningContainer ?? this.onWarningContainer,
  );

  @override
  AppColors lerp(AppColors? other, double t) => other == null
      ? this
      : AppColors(
          warning: Color.lerp(warning, other.warning, t)!,
          onWarning: Color.lerp(onWarning, other.onWarning, t)!,
          warningContainer: Color.lerp(
            warningContainer,
            other.warningContainer,
            t,
          )!,
          onWarningContainer: Color.lerp(
            onWarningContainer,
            other.onWarningContainer,
            t,
          )!,
        );
}

/// "Feira da Manhã": leaf green to act, terracotta for money, plum for people.
/// Values come from docs/02-ux.md §6, where the contrasts are recorded.
abstract final class AppTheme {
  static const displayFont = 'Bricolage Grotesque';
  static const textFont = 'Atkinson Hyperlegible';

  static ThemeData light() => _build(_light, AppColors.light);
  static ThemeData dark() => _build(_dark, AppColors.dark);

  static const _light = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF0B6B4F),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFBFEBD6),
    onPrimaryContainer: Color(0xFF00382A),
    secondary: Color(0xFF9A4A12),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFFFDCC2),
    onSecondaryContainer: Color(0xFF4A1F00),
    tertiary: Color(0xFF6B4BA1),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFE9DDFF),
    onTertiaryContainer: Color(0xFF2C0F5C),
    error: Color(0xFFB3261E),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFF9DEDC),
    onErrorContainer: Color(0xFF5C100C),
    surface: Color(0xFFFBF9F4),
    onSurface: Color(0xFF1C1F1B),
    onSurfaceVariant: Color(0xFF4C524B),
    surfaceDim: Color(0xFFE9E5DB),
    surfaceBright: Color(0xFFFBF9F4),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF6F3EC),
    surfaceContainer: Color(0xFFF1EEE6),
    surfaceContainerHigh: Color(0xFFE9E5DB),
    surfaceContainerHighest: Color(0xFFE9E5DB),
    outline: Color(0xFF737A71),
    outlineVariant: Color(0xFFCFCDC2),
    inverseSurface: Color(0xFF2F332E),
    onInverseSurface: Color(0xFFF1EEE6),
    inversePrimary: Color(0xFF7FD8B2),
    surfaceTint: Color(0x00000000),
  );

  static const _dark = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF7FD8B2),
    onPrimary: Color(0xFF00382A),
    primaryContainer: Color(0xFF0A5340),
    onPrimaryContainer: Color(0xFFBFEBD6),
    secondary: Color(0xFFFFB782),
    onSecondary: Color(0xFF4A1F00),
    secondaryContainer: Color(0xFF6E3408),
    onSecondaryContainer: Color(0xFFFFDCC2),
    tertiary: Color(0xFFD1BCFF),
    onTertiary: Color(0xFF3B1D71),
    tertiaryContainer: Color(0xFF523489),
    onTertiaryContainer: Color(0xFFE9DDFF),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF5C100C),
    errorContainer: Color(0xFF8C1D18),
    onErrorContainer: Color(0xFFF9DEDC),
    surface: Color(0xFF121512),
    onSurface: Color(0xFFE6E5DE),
    onSurfaceVariant: Color(0xFFC1C7BD),
    surfaceDim: Color(0xFF121512),
    surfaceBright: Color(0xFF282C28),
    surfaceContainerLowest: Color(0xFF0D100D),
    surfaceContainerLow: Color(0xFF181B18),
    surfaceContainer: Color(0xFF1D211D),
    surfaceContainerHigh: Color(0xFF282C28),
    surfaceContainerHighest: Color(0xFF282C28),
    outline: Color(0xFF8B9289),
    outlineVariant: Color(0xFF434942),
    inverseSurface: Color(0xFFE6E5DE),
    onInverseSurface: Color(0xFF1C1F1B),
    inversePrimary: Color(0xFF0B6B4F),
    surfaceTint: Color(0x00000000),
  );

  static TextTheme _text(ColorScheme c) {
    TextStyle style(
      double size,
      double line, {
      String font = textFont,
      FontWeight weight = FontWeight.w400,
      Color? color,
    }) => TextStyle(
      fontFamily: font,
      fontSize: size,
      height: line / size,
      fontWeight: weight,
      letterSpacing: 0,
      color: color ?? c.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final display = style(28, 36, font: displayFont, weight: FontWeight.w600);
    final title = style(22, 28, font: displayFont, weight: FontWeight.w600);
    final section = style(16, 24, weight: FontWeight.w700);
    final body = style(17, 24);
    final detail = style(14, 20);
    final label = style(14, 20, weight: FontWeight.w700);
    return TextTheme(
      displayLarge: display,
      displayMedium: display,
      displaySmall: display,
      headlineLarge: display,
      headlineMedium: display,
      headlineSmall: title,
      titleLarge: title,
      titleMedium: section,
      titleSmall: label,
      bodyLarge: body,
      bodyMedium: detail,
      bodySmall: detail.copyWith(color: c.onSurfaceVariant),
      labelLarge: label,
      labelMedium: label,
      labelSmall: label,
    );
  }

  static ThemeData _build(ColorScheme c, AppColors colors) {
    final text = _text(c);
    final rounded14 = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    const buttonSize = Size(64, 52);
    const buttonPadding = EdgeInsets.symmetric(horizontal: 20, vertical: 12);
    OutlineInputBorder field(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      colorScheme: c,
      extensions: [colors],
      fontFamily: textFont,
      textTheme: text,
      scaffoldBackgroundColor: c.surface,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: c.surface,
        foregroundColor: c.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: c.surfaceContainer,
        indicatorColor: c.primaryContainer,
        selectedIconTheme: IconThemeData(color: c.onPrimaryContainer),
        unselectedIconTheme: IconThemeData(color: c.onSurfaceVariant),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surfaceContainer,
        indicatorColor: c.primaryContainer,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            size: 24,
            color: s.contains(WidgetState.selected)
                ? c.onPrimaryContainer
                : c.onSurfaceVariant,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelMedium!.copyWith(
            color: s.contains(WidgetState.selected)
                ? c.onSurface
                : c.onSurfaceVariant,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonSize,
          padding: buttonPadding,
          shape: rounded14,
          textStyle: text.titleMedium,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          minimumSize: buttonSize,
          padding: buttonPadding,
          shape: rounded14,
          textStyle: text.titleMedium,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonSize,
          padding: buttonPadding,
          shape: rounded14,
          side: BorderSide(color: c.outline),
          textStyle: text.titleMedium,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: rounded14,
          textStyle: text.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.primary,
        foregroundColor: c.onPrimary,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        extendedTextStyle: text.titleMedium,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: c.surfaceContainerLowest,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        hintStyle: text.bodyLarge!.copyWith(color: c.onSurfaceVariant),
        labelStyle: text.bodyLarge!.copyWith(color: c.onSurfaceVariant),
        errorMaxLines: 3,
        helperMaxLines: 3,
        border: field(c.outline),
        enabledBorder: field(c.outline),
        disabledBorder: field(c.outlineVariant),
        focusedBorder: field(c.primary, 2),
        errorBorder: field(c.error),
        focusedErrorBorder: field(c.error, 2),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide(color: c.outline),
        backgroundColor: c.surface,
        selectedColor: c.primaryContainer,
        checkmarkColor: c.onPrimaryContainer,
        labelStyle: text.labelLarge,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      ),
      cardTheme: CardThemeData(
        color: c.surfaceContainer,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: rounded14,
      ),
      listTileTheme: ListTileThemeData(
        minTileHeight: 64,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        titleTextStyle: text.bodyLarge,
        subtitleTextStyle: text.bodySmall,
        leadingAndTrailingTextStyle: text.labelLarge,
        iconColor: c.onSurfaceVariant,
      ),
      checkboxTheme: CheckboxThemeData(
        shape: const CircleBorder(),
        side: BorderSide(color: c.outline, width: 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(48, 48),
          selectedBackgroundColor: c.primaryContainer,
          selectedForegroundColor: c.onPrimaryContainer,
          side: BorderSide(color: c.outline),
          textStyle: text.labelLarge,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelStyle: text.titleMedium,
        unselectedLabelStyle: text.titleMedium,
        dividerColor: c.outlineVariant,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.primary,
        linearTrackColor: c.surfaceContainerHigh,
        linearMinHeight: 8,
        borderRadius: BorderRadius.circular(4),
      ),
      dividerTheme: DividerThemeData(
        color: c.outlineVariant,
        space: 1,
        thickness: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyLarge,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        modalBackgroundColor: c.surface,
        dragHandleColor: c.outline,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.inverseSurface,
        actionTextColor: c.inversePrimary,
        contentTextStyle: text.bodyLarge!.copyWith(color: c.onInverseSurface),
        shape: rounded14,
        insetPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      ),
    );
  }
}
