import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Geometry and typography metadata for a single OCR text block.
class OcrLayoutItem {
  const OcrLayoutItem({
    required this.index,
    required this.text,
    required this.points,
    required this.angleDegrees,
    required this.textDirection,
  });

  final int index;
  final String text;
  final List<Offset> points;
  final double angleDegrees;
  final String textDirection;

  double get left => points.map((p) => p.dx).reduce(math.min);
  double get top => points.map((p) => p.dy).reduce(math.min);
  double get right => points.map((p) => p.dx).reduce(math.max);
  double get bottom => points.map((p) => p.dy).reduce(math.max);
  double get width => math.max(1.0, right - left);
  double get height => math.max(1.0, bottom - top);
  double get centerX => (left + right) / 2;
  double get centerY => (top + bottom) / 2;
}

/// Pure-Dart document layout analyzer for §8.4:
/// - Multi-column reading order recovery (2/3+ column documents, menus, papers)
/// - Vertical text detection & top-to-bottom column formatting
/// - Skewed / perspective quad transform computation
/// - Adaptive ink contrast for rendering directly over OpenCV-inpainted regions
abstract final class OcrLayoutEngine {
  static final _cjkPattern = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaff]');

  /// Detects whether a text box should be rendered vertically (top-to-bottom).
  static bool isVertical(OcrLayoutItem item) {
    if (item.textDirection == 'vertical' || item.textDirection == 'ttb') {
      return true;
    }
    final normalizedAngle = item.angleDegrees.abs() % 180;
    if ((normalizedAngle - 90).abs() <= 18) return true;
    final trimmed = item.text.trim();
    if (trimmed.length < 2) return false;
    final aspect = item.height / item.width;
    if (aspect < 1.65) return false;
    final cjkCount = _cjkPattern.allMatches(trimmed).length;
    return cjkCount >= 2 || aspect >= 2.2;
  }

  /// Recovers multi-column reading order by clustering lines into vertical
  /// columns via X-projection intervals while keeping full-width headers and
  /// footers in their natural top-to-bottom bands.
  ///
  /// Returns the ordered list of original indices.
  static List<int> orderMultiColumn(
    List<OcrLayoutItem> items, {
    required double imageWidth,
    bool rightToLeftColumns = false,
  }) {
    if (items.length <= 1) {
      return [for (final item in items) item.index];
    }
    final safeWidth = math.max(1.0, imageWidth);
    final wideThreshold = safeWidth * 0.62;

    // Separate full-width spanning lines (titles/headers/footers) from column lines.
    final narrow = <OcrLayoutItem>[];
    final spanning = <OcrLayoutItem>[];
    for (final item in items) {
      if (item.width >= wideThreshold) {
        spanning.add(item);
      } else {
        narrow.add(item);
      }
    }

    if (narrow.length < 2) {
      final sorted = [...items]
        ..sort((a, b) {
          final dy = a.top.compareTo(b.top);
          return dy != 0 ? dy : a.left.compareTo(b.left);
        });
      return [for (final item in sorted) item.index];
    }

    // Cluster narrow items into columns by overlapping X intervals.
    final byLeft = [...narrow]..sort((a, b) => a.left.compareTo(b.left));
    final columns = <_ColumnBand>[];
    for (final item in byLeft) {
      _ColumnBand? best;
      var bestOverlap = 0.0;
      for (final col in columns) {
        final overlap =
            math.min(col.right, item.right) - math.max(col.left, item.left);
        final minWidth = math.min(col.right - col.left, item.width);
        final ratio = minWidth > 0 ? overlap / minWidth : 0.0;
        if (ratio > 0.25 && ratio > bestOverlap) {
          bestOverlap = ratio;
          best = col;
        }
      }
      if (best != null) {
        best.add(item);
      } else {
        columns.add(_ColumnBand(item));
      }
    }

    // If only 1 column detected, standard top-to-bottom sort.
    if (columns.length <= 1) {
      final sorted = [...items]
        ..sort((a, b) {
          final dy = a.top.compareTo(b.top);
          return dy != 0 ? dy : a.left.compareTo(b.left);
        });
      return [for (final item in sorted) item.index];
    }

    // Order columns left-to-right (or right-to-left for vertical CJK / RTL).
    columns.sort(
      (a, b) => rightToLeftColumns
          ? b.left.compareTo(a.left)
          : a.left.compareTo(b.left),
    );
    for (final col in columns) {
      col.items.sort((a, b) {
        final dy = a.top.compareTo(b.top);
        return dy != 0 ? dy : a.left.compareTo(b.left);
      });
    }

    // Place headers (above column tops), then columns, then footers (below column bottoms).
    final minColTop = columns.map((c) => c.top).reduce(math.min);
    final maxColBottom = columns.map((c) => c.bottom).reduce(math.max);
    final headers = spanning
        .where((s) => s.centerY < minColTop)
        .toList()
      ..sort((a, b) => a.top.compareTo(b.top));
    final footers = spanning
        .where((s) => s.centerY >= maxColBottom)
        .toList()
      ..sort((a, b) => a.top.compareTo(b.top));
    final middleSpanning = spanning
        .where((s) => s.centerY >= minColTop && s.centerY < maxColBottom)
        .toList()
      ..sort((a, b) => a.top.compareTo(b.top));

    return [
      for (final h in headers) h.index,
      for (final m in middleSpanning) m.index,
      for (final col in columns)
        for (final item in col.items) item.index,
      for (final f in footers) f.index,
    ];
  }

  /// Computes a 2D affine/perspective-like [Matrix4] capturing both rotation
  /// and shear (skew) from a 4-point OCR polygon `[TL, TR, BR, BL]`.
  static Matrix4 computeQuadMatrix(
    List<Offset> points, {
    double fallbackAngleDegrees = 0,
  }) {
    if (points.length != 4) {
      return Matrix4.rotationZ(fallbackAngleDegrees * math.pi / 180);
    }
    final tl = points[0];
    final tr = points[1];
    final br = points[2];
    final bl = points[3];

    final topVec = tr - tl;
    final leftVec = bl - tl;
    if (topVec.distance < 1.0 || leftVec.distance < 1.0) {
      return Matrix4.rotationZ(fallbackAngleDegrees * math.pi / 180);
    }

    // Angle of the top baseline edge.
    final angle = math.atan2(topVec.dy, topVec.dx);
    // Perpendicular angle expected for the left edge (angle + 90 deg).
    final leftAngle = math.atan2(leftVec.dy, leftVec.dx);
    final skewAngle = (leftAngle - (angle + math.pi / 2)).clamp(-0.45, 0.45);
    // Subtle perspective foreshortening ratio between top and bottom widths.
    final bottomWidth = (br - bl).distance;
    final topWidth = topVec.distance;
    final taper = ((bottomWidth - topWidth) / math.max(topWidth, 1.0))
        .clamp(-0.25, 0.25);

    final matrix = Matrix4.identity();
    if (taper.abs() > 0.04) {
      matrix.setEntry(3, 1, taper * 0.002);
    }
    matrix.rotateZ(angle);
    if (skewAngle.abs() > 0.03) {
      matrix.multiply(
        Matrix4(
          1, 0, 0, 0,
          math.tan(skewAngle), 1, 0, 0,
          0, 0, 1, 0,
          0, 0, 0, 1,
        ),
      );
    }
    return matrix;
  }

  /// Chooses high-contrast foreground ink color and subtle backing/shadow for
  /// translated text rendered directly over an OpenCV-inpainted background.
  static ({Color ink, Color? subtleBacking, Color shadow}) adaptiveTextStyle(
    Color sampledBackground,
  ) {
    final luminance = sampledBackground.computeLuminance();
    if (luminance > 0.48) {
      return (
        ink: const Color(0xFF111827),
        subtleBacking: sampledBackground.withValues(alpha: 0.35),
        shadow: const Color(0x40FFFFFF),
      );
    }
    return (
      ink: const Color(0xFFF8FAFC),
      subtleBacking: sampledBackground.withValues(alpha: 0.38),
      shadow: const Color(0x70000000),
    );
  }
}

class _ColumnBand {
  _ColumnBand(OcrLayoutItem first)
    : left = first.left,
      right = first.right,
      top = first.top,
      bottom = first.bottom,
      items = [first];

  double left;
  double right;
  double top;
  double bottom;
  final List<OcrLayoutItem> items;

  void add(OcrLayoutItem item) {
    items.add(item);
    left = math.min(left, item.left);
    right = math.max(right, item.right);
    top = math.min(top, item.top);
    bottom = math.max(bottom, item.bottom);
  }
}
