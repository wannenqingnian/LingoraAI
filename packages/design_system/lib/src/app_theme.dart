import 'package:flutter/material.dart';

/// Visual design language selectable by the user.
enum AppThemeStyle {
  material3('material3', 'Material Design 3', '冷矿灰分层、柔和圆角与高可读性'),
  liquidGlass('liquidGlass', '液态玻璃', '轻薄通透磨砂、光学高光边缘与果冻反馈');

  const AppThemeStyle(this.storageValue, this.label, this.description);

  final String storageValue;
  final String label;
  final String description;

  static AppThemeStyle fromStorage(String? value) =>
      AppThemeStyle.values.firstWhere(
        (style) => style.storageValue == value || style.name == value,
        orElse: () => AppThemeStyle.liquidGlass,
      );
}

/// Preset or user-defined accent colors for both themes.
final class AppAccentPalette {
  static const jade = AppAccentPalette._(
    'jade',
    '深青绿',
    Color(0xFF0B7376),
    Color(0xFF38A3A5),
    Color(0xFF69D3D5),
  );
  static const ocean = AppAccentPalette._(
    'ocean',
    '深海蓝',
    Color(0xFF1D5FD6),
    Color(0xFF3B82F6),
    Color(0xFF60A5FA),
  );
  static const indigo = AppAccentPalette._(
    'indigo',
    '矿石靛',
    Color(0xFF4F52C9),
    Color(0xFF6E71DE),
    Color(0xFF9396F2),
  );
  static const amber = AppAccentPalette._(
    'amber',
    '琥珀金',
    Color(0xFFB46218),
    Color(0xFFD9822B),
    Color(0xFFF0A756),
  );
  static const rose = AppAccentPalette._(
    'rose',
    '绯樱红',
    Color(0xFFC0395D),
    Color(0xFFDC5C7D),
    Color(0xFFEF8AA4),
  );
  static const values = [jade, ocean, indigo, amber, rose];
  static final _hexPattern = RegExp(r'^#?([0-9a-fA-F]{6})$');

  const AppAccentPalette._(
    this.storageValue,
    this.label,
    this.seed,
    this.glowSecondary,
    this.glowTertiary,
  );

  final String storageValue;
  final String label;
  final Color seed;
  final Color glowSecondary;
  final Color glowTertiary;

  bool get isCustom => storageValue.startsWith('#');

  static AppAccentPalette? tryCustom(String value) {
    final hex = _hexPattern.firstMatch(value.trim())?.group(1);
    if (hex == null) return null;
    return AppAccentPalette.custom(
      Color(0xff000000 | int.parse(hex, radix: 16)),
    );
  }

  factory AppAccentPalette.custom(Color seed) {
    final hex = seed.toARGB32().toRadixString(16).padLeft(8, '0').substring(2);
    return AppAccentPalette._(
      '#${hex.toUpperCase()}',
      '自定义颜色',
      seed,
      Color.lerp(seed, Colors.white, 0.25)!,
      Color.lerp(seed, Colors.white, 0.42)!,
    );
  }

  static AppAccentPalette fromStorage(String? value) =>
      tryCustom(value ?? '') ??
      values.firstWhere(
        (palette) => palette.storageValue == value,
        orElse: () => jade,
      );

  @override
  bool operator ==(Object other) =>
      other is AppAccentPalette && other.storageValue == storageValue;

  @override
  int get hashCode => storageValue.hashCode;
}

/// Persisted theme configuration bundle.
typedef AppThemeSettings = ({
  AppThemeStyle style,
  ThemeMode mode,
  AppAccentPalette accent,
  bool glassBlurEnabled,
});

const AppThemeSettings defaultAppThemeSettings = (
  style: AppThemeStyle.liquidGlass,
  mode: ThemeMode.system,
  accent: AppAccentPalette.jade,
  glassBlurEnabled: false,
);

ThemeMode themeModeFromStorage(String? value) => switch (value) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

String themeModeToStorage(ThemeMode mode) => switch (mode) {
  ThemeMode.light => 'light',
  ThemeMode.dark => 'dark',
  ThemeMode.system => 'system',
};

/// Design tokens attached to [ThemeData] so every screen adapts seamlessly.
///
/// Mirrors the FakeGPS-next Atlas / LiquidGlassModifier optical parameters:
/// - Optional BlurRadius = 14.0
/// - Thin surface tint (0.38 light / 0.32 dark) + subtle optical primary accent
/// - Crisp directional specular highlight rim + soft outer shadow
@immutable
class LingoraThemeTokens extends ThemeExtension<LingoraThemeTokens> {
  const LingoraThemeTokens({
    required this.style,
    required this.accent,
    required this.isGlass,
    required this.cardRadius,
    required this.panelRadius,
    required this.barRadius,
    required this.pillRadius,
    required this.glassBlurSigma,
    required this.glassTint,
    required this.glassElevatedTint,
    required this.glassOpticalAccent,
    required this.glassBorder,
    required this.glassSpecularRim,
    required this.glassHighlightTop,
    required this.glassHighlightBottom,
    required this.glassShadow,
    required this.glassShadowBlur,
    required this.backdropStart,
    required this.backdropMid,
    required this.backdropEnd,
    required this.orbPrimary,
    required this.orbSecondary,
    required this.orbTertiary,
  });

  final AppThemeStyle style;
  final AppAccentPalette accent;
  final bool isGlass;
  final double cardRadius;
  final double panelRadius;
  final double barRadius;
  final double pillRadius;
  final double glassBlurSigma;
  final Color glassTint;
  final Color glassElevatedTint;
  final Color glassOpticalAccent;
  final Color glassBorder;
  final Color glassSpecularRim;
  final Color glassHighlightTop;
  final Color glassHighlightBottom;
  final Color glassShadow;
  final double glassShadowBlur;
  final Color backdropStart;
  final Color backdropMid;
  final Color backdropEnd;
  final Color orbPrimary;
  final Color orbSecondary;
  final Color orbTertiary;

  static LingoraThemeTokens of(BuildContext context) {
    final extension = Theme.of(context).extension<LingoraThemeTokens>();
    if (extension != null) return extension;
    final brightness = Theme.of(context).brightness;
    return LingoraTheme.tokensFor(
      style: AppThemeStyle.material3,
      accent: AppAccentPalette.jade,
      brightness: brightness,
    );
  }

  @override
  LingoraThemeTokens copyWith({
    AppThemeStyle? style,
    AppAccentPalette? accent,
    bool? isGlass,
    double? cardRadius,
    double? panelRadius,
    double? barRadius,
    double? pillRadius,
    double? glassBlurSigma,
    Color? glassTint,
    Color? glassElevatedTint,
    Color? glassOpticalAccent,
    Color? glassBorder,
    Color? glassSpecularRim,
    Color? glassHighlightTop,
    Color? glassHighlightBottom,
    Color? glassShadow,
    double? glassShadowBlur,
    Color? backdropStart,
    Color? backdropMid,
    Color? backdropEnd,
    Color? orbPrimary,
    Color? orbSecondary,
    Color? orbTertiary,
  }) => LingoraThemeTokens(
    style: style ?? this.style,
    accent: accent ?? this.accent,
    isGlass: isGlass ?? this.isGlass,
    cardRadius: cardRadius ?? this.cardRadius,
    panelRadius: panelRadius ?? this.panelRadius,
    barRadius: barRadius ?? this.barRadius,
    pillRadius: pillRadius ?? this.pillRadius,
    glassBlurSigma: glassBlurSigma ?? this.glassBlurSigma,
    glassTint: glassTint ?? this.glassTint,
    glassElevatedTint: glassElevatedTint ?? this.glassElevatedTint,
    glassOpticalAccent: glassOpticalAccent ?? this.glassOpticalAccent,
    glassBorder: glassBorder ?? this.glassBorder,
    glassSpecularRim: glassSpecularRim ?? this.glassSpecularRim,
    glassHighlightTop: glassHighlightTop ?? this.glassHighlightTop,
    glassHighlightBottom: glassHighlightBottom ?? this.glassHighlightBottom,
    glassShadow: glassShadow ?? this.glassShadow,
    glassShadowBlur: glassShadowBlur ?? this.glassShadowBlur,
    backdropStart: backdropStart ?? this.backdropStart,
    backdropMid: backdropMid ?? this.backdropMid,
    backdropEnd: backdropEnd ?? this.backdropEnd,
    orbPrimary: orbPrimary ?? this.orbPrimary,
    orbSecondary: orbSecondary ?? this.orbSecondary,
    orbTertiary: orbTertiary ?? this.orbTertiary,
  );

  @override
  LingoraThemeTokens lerp(ThemeExtension<LingoraThemeTokens>? other, double t) {
    if (other is! LingoraThemeTokens) return this;
    return LingoraThemeTokens(
      style: t < 0.5 ? style : other.style,
      accent: t < 0.5 ? accent : other.accent,
      isGlass: t < 0.5 ? isGlass : other.isGlass,
      cardRadius: lerpDouble(cardRadius, other.cardRadius, t),
      panelRadius: lerpDouble(panelRadius, other.panelRadius, t),
      barRadius: lerpDouble(barRadius, other.barRadius, t),
      pillRadius: lerpDouble(pillRadius, other.pillRadius, t),
      glassBlurSigma: lerpDouble(glassBlurSigma, other.glassBlurSigma, t),
      glassTint: Color.lerp(glassTint, other.glassTint, t) ?? glassTint,
      glassElevatedTint:
          Color.lerp(glassElevatedTint, other.glassElevatedTint, t) ??
          glassElevatedTint,
      glassOpticalAccent:
          Color.lerp(glassOpticalAccent, other.glassOpticalAccent, t) ??
          glassOpticalAccent,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t) ?? glassBorder,
      glassSpecularRim:
          Color.lerp(glassSpecularRim, other.glassSpecularRim, t) ??
          glassSpecularRim,
      glassHighlightTop:
          Color.lerp(glassHighlightTop, other.glassHighlightTop, t) ??
          glassHighlightTop,
      glassHighlightBottom:
          Color.lerp(glassHighlightBottom, other.glassHighlightBottom, t) ??
          glassHighlightBottom,
      glassShadow: Color.lerp(glassShadow, other.glassShadow, t) ?? glassShadow,
      glassShadowBlur: lerpDouble(glassShadowBlur, other.glassShadowBlur, t),
      backdropStart:
          Color.lerp(backdropStart, other.backdropStart, t) ?? backdropStart,
      backdropMid: Color.lerp(backdropMid, other.backdropMid, t) ?? backdropMid,
      backdropEnd: Color.lerp(backdropEnd, other.backdropEnd, t) ?? backdropEnd,
      orbPrimary: Color.lerp(orbPrimary, other.orbPrimary, t) ?? orbPrimary,
      orbSecondary:
          Color.lerp(orbSecondary, other.orbSecondary, t) ?? orbSecondary,
      orbTertiary: Color.lerp(orbTertiary, other.orbTertiary, t) ?? orbTertiary,
    );
  }

  static double lerpDouble(double a, double b, double t) => a + (b - a) * t;
}

/// Factory for Atlas-inspired Material Design 3 and Liquid Glass [ThemeData].
final class LingoraTheme {
  const LingoraTheme._();

  static ColorScheme _atlasColorScheme({
    required AppAccentPalette accent,
    required Brightness brightness,
  }) {
    final isDark = brightness == Brightness.dark;
    if (accent == AppAccentPalette.jade) {
      return isDark
          ? const ColorScheme.dark(
              primary: Color(0xFF69D3D5),
              onPrimary: Color(0xFF0A3637),
              primaryContainer: Color(0xFF1A4B4C),
              onPrimaryContainer: Color(0xFFC4EFEF),
              inversePrimary: Color(0xFF0B7376),
              secondary: Color(0xFFB8BABC),
              onSecondary: Color(0xFF2B2D2E),
              secondaryContainer: Color(0xFF303234),
              onSecondaryContainer: Color(0xFFE8E9EA),
              tertiary: Color(0xFFB8BABC),
              onTertiary: Color(0xFF2B2D2E),
              tertiaryContainer: Color(0xFF303234),
              onTertiaryContainer: Color(0xFFE8E9EA),
              surface: Color(0xFF0A0A0B),
              onSurface: Color(0xFFF4F4F5),
              onSurfaceVariant: Color(0xFFB6B8BA),
              surfaceContainerLowest: Color(0xFF000000),
              surfaceContainerLow: Color(0xFF0F1012),
              surfaceContainer: Color(0xFF151618),
              surfaceContainerHigh: Color(0xFF1B1C1E),
              surfaceContainerHighest: Color(0xFF232426),
              outline: Color(0xFF85888A),
              outlineVariant: Color(0xFF2B2D2F),
              error: Color(0xFFFFB4AB),
              onError: Color(0xFF4A0B0B),
              errorContainer: Color(0xFF5A1718),
              onErrorContainer: Color(0xFFFFDAD6),
            )
          : const ColorScheme.light(
              primary: Color(0xFF0B7376),
              onPrimary: Color(0xFFFFFFFF),
              primaryContainer: Color(0xFFE6F2F2),
              onPrimaryContainer: Color(0xFF0B3536),
              inversePrimary: Color(0xFF6FD4D6),
              secondary: Color(0xFF626669),
              onSecondary: Color(0xFFFFFFFF),
              secondaryContainer: Color(0xFFF1F2F3),
              onSecondaryContainer: Color(0xFF2A2D2F),
              tertiary: Color(0xFF6B6E71),
              onTertiary: Color(0xFFFFFFFF),
              tertiaryContainer: Color(0xFFF1F2F3),
              onTertiaryContainer: Color(0xFF2A2D2F),
              surface: Color(0xFFFFFFFF),
              onSurface: Color(0xFF111214),
              onSurfaceVariant: Color(0xFF676B6E),
              surfaceContainerLowest: Color(0xFFFFFFFF),
              surfaceContainerLow: Color(0xFFFAFAFB),
              surfaceContainer: Color(0xFFF5F5F6),
              surfaceContainerHigh: Color(0xFFEFEFF1),
              surfaceContainerHighest: Color(0xFFE8E9EA),
              outline: Color(0xFF8B8F92),
              outlineVariant: Color(0xFFE6E7E8),
              error: Color(0xFFC43D3D),
              onError: Color(0xFFFFFFFF),
              errorContainer: Color(0xFFFBEAEA),
              onErrorContainer: Color(0xFF4A0B0B),
            );
    }
    final seeded = ColorScheme.fromSeed(
      seedColor: accent.seed,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
    );
    // Keep Atlas cool-mineral neutral surfaces with the chosen accent signal.
    return isDark
        ? seeded.copyWith(
            surface: const Color(0xFF0A0A0B),
            surfaceContainerLowest: const Color(0xFF000000),
            surfaceContainerLow: const Color(0xFF0F1012),
            surfaceContainer: const Color(0xFF151618),
            surfaceContainerHigh: const Color(0xFF1B1C1E),
            surfaceContainerHighest: const Color(0xFF232426),
            outlineVariant: const Color(0xFF2B2D2F),
          )
        : seeded.copyWith(
            surface: const Color(0xFFFFFFFF),
            surfaceContainerLowest: const Color(0xFFFFFFFF),
            surfaceContainerLow: const Color(0xFFFAFAFB),
            surfaceContainer: const Color(0xFFF5F5F6),
            surfaceContainerHigh: const Color(0xFFEFEFF1),
            surfaceContainerHighest: const Color(0xFFE8E9EA),
            outlineVariant: const Color(0xFFE6E7E8),
          );
  }

  static LingoraThemeTokens tokensFor({
    required AppThemeStyle style,
    required AppAccentPalette accent,
    required Brightness brightness,
    bool glassBlurEnabled = false,
  }) {
    final isDark = brightness == Brightness.dark;
    final isGlass = style == AppThemeStyle.liquidGlass;
    final container = isDark
        ? const Color(0xFF1B1C1E)
        : const Color(0xFFEFEFF1);
    return LingoraThemeTokens(
      style: style,
      accent: accent,
      isGlass: isGlass,
      cardRadius: 24,
      panelRadius: 18,
      barRadius: 36,
      pillRadius: 999,
      glassBlurSigma: isGlass && glassBlurEnabled ? 14 : 0,
      glassTint: container.withValues(alpha: isDark ? 0.32 : 0.42),
      glassElevatedTint: (isDark ? const Color(0xFF232426) : Colors.white)
          .withValues(alpha: isDark ? 0.40 : 0.56),
      glassOpticalAccent: accent.seed.withValues(alpha: isDark ? 0.045 : 0.03),
      glassBorder: Colors.white.withValues(alpha: isDark ? 0.14 : 0.34),
      glassSpecularRim: Colors.white.withValues(alpha: isDark ? 0.52 : 0.84),
      glassHighlightTop: Colors.white.withValues(alpha: isDark ? 0.11 : 0.58),
      glassHighlightBottom: Colors.white.withValues(alpha: isDark ? 0.01 : 0.06),
      glassShadow: Colors.black.withValues(alpha: isDark ? 0.30 : 0.10),
      glassShadowBlur: isDark ? 16 : 14,
      backdropStart: isDark
          ? const Color(0xFF06080A)
          : const Color(0xFFF3F5F7),
      backdropMid: isDark
          ? const Color(0xFF0C1013)
          : Color.lerp(const Color(0xFFF6F8F9), accent.seed, 0.035)!,
      backdropEnd: isDark
          ? const Color(0xFF090B0E)
          : const Color(0xFFEEF1F4),
      orbPrimary: accent.seed.withValues(alpha: isDark ? 0.24 : 0.16),
      orbSecondary: accent.glowSecondary.withValues(alpha: isDark ? 0.16 : 0.12),
      orbTertiary: accent.glowTertiary.withValues(alpha: isDark ? 0.14 : 0.10),
    );
  }

  static ThemeData build({
    required AppThemeStyle style,
    required AppAccentPalette accent,
    required Brightness brightness,
    bool glassBlurEnabled = false,
  }) {
    final isDark = brightness == Brightness.dark;
    final isGlass = style == AppThemeStyle.liquidGlass;
    final scheme = _atlasColorScheme(accent: accent, brightness: brightness);
    final tokens = tokensFor(
      style: style,
      accent: accent,
      brightness: brightness,
      glassBlurEnabled: glassBlurEnabled,
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      extensions: [tokens],
    );

    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.cardRadius),
      side: BorderSide(
        color: isGlass
            ? tokens.glassBorder
            : scheme.outlineVariant.withValues(alpha: 0.68),
        width: isGlass ? 0.8 : 1.0,
      ),
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(tokens.panelRadius),
      borderSide: BorderSide(
        color: isGlass
            ? tokens.glassBorder
            : scheme.outlineVariant.withValues(alpha: 0.85),
      ),
    );

    final focusedInputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(tokens.panelRadius),
      borderSide: BorderSide(color: scheme.primary, width: 1.6),
    );

    return base.copyWith(
      scaffoldBackgroundColor: isGlass
          ? Colors.transparent
          : scheme.surface,
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        backgroundColor: isGlass ? Colors.transparent : scheme.surface,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        titleTextStyle: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        color: isGlass
            ? tokens.glassTint
            : scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: cardShape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isGlass
            ? (isDark ? const Color(0xFF15181C) : const Color(0xFFF7F9FA))
            : scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(
            color: isGlass
                ? tokens.glassBorder
                : scheme.outlineVariant.withValues(alpha: 0.65),
          ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isGlass
            ? (isDark
                  ? const Color(0xFF141619).withValues(alpha: 0.92)
                  : Colors.white.withValues(alpha: 0.90))
            : scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        side: BorderSide(
          color: isGlass
              ? tokens.glassBorder
              : scheme.outlineVariant.withValues(alpha: 0.72),
        ),
        backgroundColor: isGlass
            ? tokens.glassTint
            : scheme.surfaceContainerLow,
        selectedColor: scheme.primaryContainer,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          backgroundColor: isGlass ? tokens.glassTint : null,
          side: BorderSide(
            color: isGlass
                ? tokens.glassBorder
                : scheme.outlineVariant,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
          ),
          side: WidgetStatePropertyAll(
            BorderSide(
              color: isGlass
                  ? tokens.glassBorder
                  : scheme.outlineVariant,
            ),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isGlass
            ? tokens.glassTint
            : scheme.surfaceContainerHighest.withValues(
                alpha: isDark ? 0.42 : 0.55,
              ),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: focusedInputBorder,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: isGlass
            ? tokens.glassBorder.withValues(alpha: 0.5)
            : scheme.outlineVariant.withValues(alpha: 0.65),
        thickness: 1,
        space: 1,
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        iconColor: scheme.onSurfaceVariant,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}
