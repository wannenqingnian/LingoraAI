import 'dart:ui';

import 'package:flutter/widgets.dart' as widgets;
import 'package:flutter/material.dart' as material;

import '../l10n/ui_translations.dart';

/// Translates UI strings while leaving user-provided content untouched.
final class UiText {
  const UiText._();

  static final Map<String, List<_UiPattern>> _patternCache = {};
  static final RegExp _han = RegExp(r'[\u3400-\u9fff]');
  static Locale _currentLocale = const Locale('zh');

  static void activateLocale(Locale locale) => _currentLocale = locale;

  static widgets.Widget enableLocalization(widgets.Widget child) =>
      _UiTextScope(child: child);

  static bool isLocalizationEnabled(widgets.BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_UiTextScope>() != null;

  static String translate(String source, Locale locale) {
    if (locale.languageCode == 'zh' && locale.scriptCode == null) return source;
    final localeName = locale.scriptCode == 'Hant'
        ? 'zh_Hant'
        : locale.languageCode;
    final translations = uiTranslations[localeName] ?? uiTranslations['en']!;
    final exact = translations[source];
    if (exact != null) return exact;
    if (!_han.hasMatch(source)) return source;

    final patterns = _patternCache.putIfAbsent(localeName, () {
      return [
        for (final entry in translations.entries)
          if (entry.key.contains(r'$'))
            _UiPattern.parse(entry.key, entry.value),
      ]..sort(
        (left, right) => right.source.length.compareTo(left.source.length),
      );
    });
    for (final pattern in patterns) {
      final translated = pattern.translate(source);
      if (translated != null) return translated;
    }
    return _translateSegment(source, translations);
  }

  static String translateCurrent(String source) =>
      translate(source, _currentLocale);

  static String _translateSegment(
    String source,
    Map<String, String> translations,
  ) {
    final direct = translations[source];
    if (direct != null) return direct;
    final separator = source.indexOf(' · ');
    if (separator > 0) {
      final prefix = translations[source.substring(0, separator)];
      if (prefix != null) return '$prefix${source.substring(separator)}';
    }
    return source;
  }
}

class InputDecoration extends material.InputDecoration {
  InputDecoration({
    super.icon,
    super.iconColor,
    super.label,
    String? labelText,
    super.labelStyle,
    super.floatingLabelStyle,
    super.helper,
    String? helperText,
    super.helperStyle,
    super.helperMaxLines,
    String? hintText,
    super.hint,
    super.hintStyle,
    super.hintTextDirection,
    super.hintMaxLines,
    super.hintFadeDuration,
    super.maintainHintSize,
    super.maintainLabelSize,
    super.error,
    String? errorText,
    super.errorStyle,
    super.errorMaxLines,
    super.floatingLabelBehavior,
    super.floatingLabelAlignment,
    super.isCollapsed,
    super.isDense,
    super.contentPadding,
    super.prefixIcon,
    super.prefixIconConstraints,
    super.prefix,
    String? prefixText,
    super.prefixStyle,
    super.prefixIconColor,
    super.suffixIcon,
    super.suffix,
    String? suffixText,
    super.suffixStyle,
    super.suffixIconColor,
    super.suffixIconConstraints,
    super.counter,
    String? counterText,
    super.counterStyle,
    super.filled,
    super.fillColor,
    super.focusColor,
    super.hoverColor,
    super.errorBorder,
    super.focusedBorder,
    super.focusedErrorBorder,
    super.disabledBorder,
    super.enabledBorder,
    super.border,
    super.enabled,
    String? semanticCounterText,
    super.alignLabelWithHint,
    super.constraints,
    super.visualDensity,
  }) : super(
         labelText: _translate(labelText),
         helperText: _translate(helperText),
         hintText: _translate(hintText),
         errorText: _translate(errorText),
         prefixText: _translate(prefixText),
         suffixText: _translate(suffixText),
         counterText: _translate(counterText),
         semanticCounterText: _translate(semanticCounterText),
       );

  static String? _translate(String? value) =>
      value == null ? null : UiText.translateCurrent(value);
}

class Tooltip extends material.Tooltip {
  Tooltip({
    super.key,
    String? message,
    super.richMessage,
    super.constraints,
    super.padding,
    super.margin,
    super.verticalOffset,
    super.preferBelow,
    super.excludeFromSemantics,
    super.decoration,
    super.textStyle,
    super.textAlign,
    super.waitDuration,
    super.showDuration,
    super.exitDuration,
    super.enableTapToDismiss,
    super.triggerMode,
    super.enableFeedback,
    super.onTriggered,
    super.mouseCursor,
    super.ignorePointer,
    super.positionDelegate,
    super.child,
  }) : super(
         message: message == null ? null : UiText.translateCurrent(message),
       );
}

final class _UiPattern {
  const _UiPattern(this.source, this.target, this.pattern, this.placeholders);

  final String source;
  final String target;
  final RegExp pattern;
  final List<String> placeholders;

  static final _placeholder = RegExp(
    r'\$\{[^{}\r\n]+\}|\$[A-Za-z_][A-Za-z0-9_]*',
  );

  factory _UiPattern.parse(String source, String target) {
    final placeholders = <String>[];
    final buffer = StringBuffer('^');
    var end = 0;
    for (final match in _placeholder.allMatches(source)) {
      buffer.write(RegExp.escape(source.substring(end, match.start)));
      buffer.write('(.*?)');
      placeholders.add(match.group(0)!);
      end = match.end;
    }
    buffer.write(RegExp.escape(source.substring(end)));
    buffer.write(r'$');
    return _UiPattern(
      source,
      target,
      RegExp(buffer.toString(), dotAll: true),
      placeholders,
    );
  }

  String? translate(String input) {
    final match = pattern.firstMatch(input);
    if (match == null) return null;
    var result = target;
    for (var index = 0; index < placeholders.length; index++) {
      result = result.replaceFirst(
        placeholders[index],
        match.group(index + 1)!,
      );
    }
    return result;
  }
}

/// Shared text widget that localizes interface labels at the rendering edge.
class Text extends widgets.StatelessWidget {
  const Text(
    this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.semanticsIdentifier,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : textSpan = null;

  const Text.rich(
    this.textSpan, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.semanticsIdentifier,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : data = null;

  final String? data;
  final widgets.InlineSpan? textSpan;
  final widgets.TextStyle? style;
  final widgets.StrutStyle? strutStyle;
  final widgets.TextAlign? textAlign;
  final widgets.TextDirection? textDirection;
  final Locale? locale;
  final bool? softWrap;
  final widgets.TextOverflow? overflow;
  final widgets.TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final String? semanticsIdentifier;
  final widgets.TextWidthBasis? textWidthBasis;
  final widgets.TextHeightBehavior? textHeightBehavior;
  final Color? selectionColor;

  @override
  widgets.Widget build(widgets.BuildContext context) {
    final activeLocale = locale ?? widgets.Localizations.maybeLocaleOf(context);
    final value = data;
    if (value != null) {
      return widgets.Text(
        activeLocale == null || !UiText.isLocalizationEnabled(context)
            ? value
            : UiText.translate(value, activeLocale),
        style: style,
        strutStyle: strutStyle,
        textAlign: textAlign,
        textDirection: textDirection,
        locale: locale,
        softWrap: softWrap,
        overflow: overflow,
        textScaler: textScaler,
        maxLines: maxLines,
        semanticsLabel: semanticsLabel,
        semanticsIdentifier: semanticsIdentifier,
        textWidthBasis: textWidthBasis,
        textHeightBehavior: textHeightBehavior,
        selectionColor: selectionColor,
      );
    }
    return widgets.Text.rich(
      textSpan!,
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: semanticsLabel,
      semanticsIdentifier: semanticsIdentifier,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }
}

final class _UiTextScope extends widgets.InheritedWidget {
  const _UiTextScope({required super.child});

  @override
  bool updateShouldNotify(_UiTextScope oldWidget) => false;
}
