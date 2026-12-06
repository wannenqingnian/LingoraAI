import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Text, Tooltip;

import 'app_theme.dart';
import 'package:localization/localization.dart';

/// Full-screen adaptive backdrop.
///
/// In Liquid Glass mode, renders a calm Atlas cool-mineral wash with subtle
/// deep-teal / accent refractive light pools behind the transparent [Scaffold].
/// In Material Design 3 mode, renders the crisp tonal [ColorScheme.surface].
class LingoraBackdrop extends StatelessWidget {
  const LingoraBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = LingoraThemeTokens.of(context);
    final colors = Theme.of(context).colorScheme;
    if (!tokens.isGlass) {
      return ColoredBox(color: colors.surface, child: child);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                tokens.backdropStart,
                tokens.backdropMid,
                tokens.backdropEnd,
              ],
            ),
          ),
        ),
        Positioned(
          top: -80,
          left: -60,
          child: _AmbientOrb(size: 280, color: tokens.orbPrimary),
        ),
        Positioned(
          top: 180,
          right: -90,
          child: _AmbientOrb(size: 300, color: tokens.orbSecondary),
        ),
        Positioned(
          bottom: -95,
          left: 40,
          child: _AmbientOrb(size: 310, color: tokens.orbTertiary),
        ),
        child,
      ],
    );
  }
}

class _AmbientOrb extends StatelessWidget {
  const _AmbientOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
            stops: const [0.0, 0.72],
          ),
        ),
      ),
    ),
  );
}

/// Adaptive surface card modeled on FakeGPS-next's `Modifier.liquidGlass`.
///
/// - **Liquid Glass**: Translucent cool-mineral gradients, subtle optical
///   primary tint, a directional specular rim highlight, soft ambient shadow,
///   and springy jelly press feedback without live backdrop blur.
/// - **Material Design 3**: Same smooth geometry and press feedback with a
///   solid tonal container (`surfaceContainerLow` / `surfaceContainerHigh`),
///   crisp `outlineVariant` border, and zero blur overhead.
class LingoraSurface extends StatefulWidget {
  const LingoraSurface({
    super.key,
    required this.child,
    this.padding,
    this.radius,
    this.elevated = false,
    this.tintColor,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? radius;
  final bool elevated;
  final Color? tintColor;
  final VoidCallback? onTap;

  @override
  State<LingoraSurface> createState() => _LingoraSurfaceState();
}

class _LingoraSurfaceState extends State<LingoraSurface> {
  var _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = LingoraThemeTokens.of(context);
    final colors = Theme.of(context).colorScheme;
    final radiusValue = widget.radius ?? tokens.cardRadius;
    final borderRadius = BorderRadius.circular(radiusValue);

    Widget content = widget.padding == null
        ? widget.child
        : Padding(padding: widget.padding!, child: widget.child);

    if (widget.onTap != null) {
      content = InkWell(
        borderRadius: borderRadius,
        onTap: widget.onTap,
        onHighlightChanged: _setPressed,
        child: content,
      );
    }
    content = Material(type: MaterialType.transparency, child: content);

    Widget surface;
    if (!tokens.isGlass) {
      final fill =
          widget.tintColor ??
          (widget.elevated
              ? colors.surfaceContainerHigh
              : colors.surfaceContainerLow);
      surface = DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: borderRadius,
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.68),
          ),
          boxShadow: widget.elevated
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(borderRadius: borderRadius, child: content),
      );
    } else {
      final baseTint =
          widget.tintColor ??
          (widget.elevated ? tokens.glassElevatedTint : tokens.glassTint);
      Widget glassSurface = CustomPaint(
        foregroundPainter: _SpecularRimPainter(
          radius: radiusValue,
          highlightColor: tokens.glassSpecularRim,
          borderColor: tokens.glassBorder,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: baseTint,
            borderRadius: borderRadius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                tokens.glassHighlightTop,
                tokens.glassOpticalAccent,
                tokens.glassHighlightBottom,
              ],
              stops: const [0.0, 0.45, 1.0],
            ),
          ),
          child: content,
        ),
      );
      if (tokens.glassBlurSigma > 0) {
        glassSurface = BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: tokens.glassBlurSigma,
            sigmaY: tokens.glassBlurSigma,
            tileMode: TileMode.decal,
          ),
          child: glassSurface,
        );
      }
      surface = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: [
            BoxShadow(
              color: tokens.glassShadow,
              blurRadius: tokens.glassShadowBlur,
              offset: Offset(0, widget.elevated ? 6 : 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: borderRadius,
          child: glassSurface,
        ),
      );
    }

    if (widget.onTap == null) return surface;
    return AnimatedScale(
      scale: _pressed ? 0.975 : 1.0,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutBack,
      child: surface,
    );
  }
}

/// Paints a directional specular glass rim highlight (bright top-left light
/// fading smoothly around the contour into a hairline glass edge).
class _SpecularRimPainter extends CustomPainter {
  const _SpecularRimPainter({
    required this.radius,
    required this.highlightColor,
    required this.borderColor,
  });

  final double radius;
  final Color highlightColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final clampedRadius = radius.clamp(0.0, size.shortestSide / 2);
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.45),
      Radius.circular(clampedRadius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          highlightColor,
          borderColor,
          borderColor.withValues(alpha: borderColor.a * 0.65),
          highlightColor.withValues(alpha: highlightColor.a * 0.42),
        ],
        stops: const [0.0, 0.36, 0.72, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_SpecularRimPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.highlightColor != highlightColor ||
      oldDelegate.borderColor != borderColor;
}

/// Section header with icon badge for settings and grouped lists.
class LingoraSectionHeader extends StatelessWidget {
  const LingoraSectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.trailing,
  });

  final String title;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 17, color: colors.primary),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              title,
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.primary,
                letterSpacing: 0.2,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Interactive visual theme picker shared by the quick-switch sheet & Settings.
class LingoraThemePicker extends StatelessWidget {
  const LingoraThemePicker({
    super.key,
    required this.settings,
    required this.onChanged,
    this.compact = false,
  });

  final AppThemeSettings settings;
  final ValueChanged<AppThemeSettings> onChanged;
  final bool compact;

  Future<void> _chooseCustomAccent(BuildContext context) async {
    final accent = await showDialog<AppAccentPalette>(
      context: context,
      builder: (_) => _CustomAccentDialog(initial: settings.accent),
    );
    if (accent == null || !context.mounted) return;
    onChanged((
      style: settings.style,
      mode: settings.mode,
      accent: accent,
      glassBlurEnabled: settings.glassBlurEnabled,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (
              var index = 0;
              index < AppThemeStyle.values.length;
              index++
            ) ...[
              if (index > 0) const SizedBox(width: 12),
              Expanded(
                child: _ThemeStyleCard(
                  style: AppThemeStyle.values[index],
                  accent: settings.accent,
                  selected: settings.style == AppThemeStyle.values[index],
                  onTap: () => onChanged((
                    style: AppThemeStyle.values[index],
                    mode: settings.mode,
                    accent: settings.accent,
                    glassBlurEnabled: settings.glassBlurEnabled,
                  )),
                ),
              ),
            ],
          ],
        ),
        SizedBox(height: compact ? 14 : 18),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(
            '实时模糊',
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            '为玻璃卡片启用背景模糊；关闭可提高滚动流畅度',
            style: textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          value: settings.glassBlurEnabled,
          onChanged: (value) => onChanged((
            style: settings.style,
            mode: settings.mode,
            accent: settings.accent,
            glassBlurEnabled: value,
          )),
        ),
        SizedBox(height: compact ? 8 : 12),
        Text(
          '明暗模式',
          style: textTheme.labelLarge?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: ThemeMode.system,
                icon: Icon(Icons.brightness_auto_outlined, size: 18),
                label: Text('跟随系统外观'),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                icon: Icon(Icons.light_mode_outlined, size: 18),
                label: Text('浅色'),
              ),
              ButtonSegment(
                value: ThemeMode.dark,
                icon: Icon(Icons.dark_mode_outlined, size: 18),
                label: Text('深色'),
              ),
            ],
            selected: {settings.mode},
            onSelectionChanged: (selection) => onChanged((
              style: settings.style,
              mode: selection.first,
              accent: settings.accent,
              glassBlurEnabled: settings.glassBlurEnabled,
            )),
          ),
        ),
        SizedBox(height: compact ? 14 : 18),
        Text(
          '主题色',
          style: textTheme.labelLarge?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final palette in AppAccentPalette.values)
              _AccentChip(
                palette: palette,
                selected: settings.accent == palette,
                onTap: () => onChanged((
                  style: settings.style,
                  mode: settings.mode,
                  accent: palette,
                  glassBlurEnabled: settings.glassBlurEnabled,
                )),
              ),
            ActionChip(
              avatar: Icon(
                settings.accent.isCustom
                    ? Icons.check
                    : Icons.colorize_outlined,
                color: settings.accent.isCustom ? colors.primary : null,
              ),
              label: const Text('自定义颜色'),
              onPressed: () => _chooseCustomAccent(context),
            ),
          ],
        ),
      ],
    );
  }
}

class _CustomAccentDialog extends StatefulWidget {
  const _CustomAccentDialog({required this.initial});

  final AppAccentPalette initial;

  @override
  State<_CustomAccentDialog> createState() => _CustomAccentDialogState();
}

class _CustomAccentDialogState extends State<_CustomAccentDialog> {
  late HSVColor _color = HSVColor.fromColor(widget.initial.seed);

  @override
  Widget build(BuildContext context) {
    final strings = MaterialLocalizations.of(context);
    final hue = _color.withSaturation(1).withValue(1).toColor();
    return AlertDialog(
      title: const Text('自定义颜色'),
      scrollable: true,
      content: SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 144,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final height = constraints.maxHeight;
                  void pick(Offset position) => setState(() {
                    _color = _color
                        .withSaturation((position.dx / width).clamp(0, 1))
                        .withValue(1 - (position.dy / height).clamp(0, 1));
                  });
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: GestureDetector(
                      key: const ValueKey('accent-color-plane'),
                      onPanDown: (details) => pick(details.localPosition),
                      onPanUpdate: (details) => pick(details.localPosition),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [Colors.white, hue],
                              ),
                            ),
                          ),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Colors.black],
                              ),
                            ),
                          ),
                          Positioned(
                            left: (width - 20) * _color.saturation,
                            top: (height - 20) * (1 - _color.value),
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _color.toColor(),
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2,
                                ),
                                boxShadow: const [BoxShadow(blurRadius: 2)],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      borderRadius: BorderRadius.all(Radius.circular(24)),
                      gradient: LinearGradient(
                        colors: [
                          Color(0xffff0000),
                          Color(0xffffff00),
                          Color(0xff00ff00),
                          Color(0xff00ffff),
                          Color(0xff0000ff),
                          Color(0xffff00ff),
                          Color(0xffff0000),
                        ],
                      ),
                    ),
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: Colors.transparent,
                          inactiveTrackColor: Colors.transparent,
                          thumbColor: hue,
                        ),
                        child: Slider(
                          value: _color.hue,
                          max: 360,
                          onChanged: (value) =>
                              setState(() => _color = _color.withHue(value)),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Icon(Icons.circle, color: _color.toColor()),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(
            context,
          ).pop(AppAccentPalette.custom(_color.toColor())),
          child: Text(strings.okButtonLabel),
        ),
      ],
    );
  }
}

class _ThemeStyleCard extends StatelessWidget {
  const _ThemeStyleCard({
    required this.style,
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final AppThemeStyle style;
  final AppAccentPalette accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isGlassPreview = style == AppThemeStyle.liquidGlass;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: selected
                ? colors.primaryContainer.withValues(
                    alpha: isDark ? 0.38 : 0.55,
                  )
                : colors.surfaceContainerHighest.withValues(alpha: 0.35),
            border: Border.all(
              color: selected
                  ? colors.primary
                  : colors.outlineVariant.withValues(alpha: 0.7),
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 62,
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: isGlassPreview
                      ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            accent.seed.withValues(alpha: 0.42),
                            accent.glowSecondary.withValues(alpha: 0.28),
                            (isDark
                                ? const Color(0xFF15181C)
                                : const Color(0xFFE7ECEF)),
                          ],
                        )
                      : null,
                  color: isGlassPreview ? null : colors.surfaceContainerHigh,
                ),
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 24,
                          height: 8,
                          decoration: BoxDecoration(
                            color: isGlassPreview
                                ? Colors.white.withValues(alpha: 0.78)
                                : accent.seed,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                        const Spacer(),
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isGlassPreview
                                ? Colors.white.withValues(alpha: 0.55)
                                : colors.primaryContainer,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Container(
                      height: 24,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: isGlassPreview
                            ? Colors.white.withValues(alpha: 0.38)
                            : colors.surface,
                        border: Border.all(
                          color: isGlassPreview
                              ? Colors.white.withValues(alpha: 0.80)
                              : colors.outlineVariant,
                          width: 0.9,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      style.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check_circle, size: 18, color: colors.primary),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                style.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccentChip extends StatelessWidget {
  const _AccentChip({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final AppAccentPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: selected
                ? palette.seed.withValues(alpha: 0.16)
                : colors.surfaceContainerHighest.withValues(alpha: 0.35),
            border: Border.all(
              color: selected
                  ? palette.seed
                  : colors.outlineVariant.withValues(alpha: 0.65),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [palette.seed, palette.glowSecondary],
                  ),
                ),
                child: selected
                    ? const Icon(Icons.check, size: 10, color: Colors.white)
                    : null,
              ),
              const SizedBox(width: 6),
              Text(
                palette.label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows a quick theme bottom sheet from anywhere in the app.
Future<void> showLingoraThemeSheet(
  BuildContext context, {
  required AppThemeSettings current,
  required ValueChanged<AppThemeSettings> onChanged,
}) async {
  var draft = current;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setModalState) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.palette_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '外观与主题',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                LingoraThemePicker(
                  settings: draft,
                  compact: true,
                  onChanged: (next) {
                    setModalState(() => draft = next);
                    onChanged(next);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
