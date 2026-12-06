import 'dart:io';

import 'package:flutter/services.dart';

/// Result of OpenCV automatic clarity assessment & OCR preprocessing.
final class OcrEnhancementResult {
  const OcrEnhancementResult({
    required this.file,
    required this.enhanced,
    required this.scaleFactor,
    required this.sharpnessScore,
    required this.meanLuma,
    required this.contrastStd,
    required this.isBlurry,
    required this.isSeverelyBlurry,
    required this.appliedSteps,
  });

  final File file;
  final bool enhanced;
  final double scaleFactor;
  final double sharpnessScore;
  final double meanLuma;
  final double contrastStd;
  final bool isBlurry;
  final bool isSeverelyBlurry;
  final List<String> appliedSteps;

  static OcrEnhancementResult? fromMap(Map<Object?, Object?>? raw) {
    if (raw == null) return null;
    final path = raw['outputPath'] as String?;
    if (path == null || path.isEmpty) return null;
    final stepsRaw = raw['appliedSteps'] as List<Object?>? ?? const [];
    return OcrEnhancementResult(
      file: File(path),
      enhanced: raw['enhanced'] as bool? ?? false,
      scaleFactor: (raw['scaleFactor'] as num?)?.toDouble() ?? 1.0,
      sharpnessScore: (raw['sharpnessScore'] as num?)?.toDouble() ?? 0.0,
      meanLuma: (raw['meanLuma'] as num?)?.toDouble() ?? 128.0,
      contrastStd: (raw['contrastStd'] as num?)?.toDouble() ?? 50.0,
      isBlurry: raw['isBlurry'] as bool? ?? false,
      isSeverelyBlurry: raw['isSeverelyBlurry'] as bool? ?? false,
      appliedSteps: [for (final s in stepsRaw) if (s is String) s],
    );
  }

  String describeStepsZh() {
    if (appliedSteps.isEmpty) return '';
    return appliedSteps
        .map((step) {
          switch (step) {
            case 'upscale':
              return '分辨率放大';
            case 'clahe':
              return '光照校正';
            case 'denoise_sharpen':
              return '去噪锐化';
            default:
              return step;
          }
        })
        .join(' + ');
  }
}

/// Offline OpenCV 4.10.0 native image processing bridge.
///
/// Provides Telea inpainting background restoration, Lab CLAHE illumination
/// correction, and 4-point perspective deskewing on Android, with graceful
/// `null`/`false` fallback on platforms where the native channel is absent.
final class OpenCvImageService {
  const OpenCvImageService();

  static const _channel = MethodChannel('app.lingora/image_proc');

  Future<bool> isAvailable() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openCvAvailable') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Erases OCR text polygons and reconstructs the underlying background using
  /// OpenCV Telea inpainting. Returns the output [File] on success, or `null`
  /// if OpenCV is unavailable or fails.
  Future<File?> inpaintRegions({
    required File image,
    required List<List<({double x, double y})>> polygons,
    required File output,
    double radius = 5.0,
    int dilatePx = 8,
  }) async {
    if (!Platform.isAndroid || polygons.isEmpty) return null;
    try {
      final path = await _channel.invokeMethod<String>('inpaintRegions', {
        'imagePath': image.path,
        'outputPath': output.path,
        'radius': radius,
        'dilatePx': dilatePx,
        'polygons': [
          for (final poly in polygons)
            [
              for (final pt in poly) [pt.x, pt.y],
            ],
        ],
      });
      if (path == null || path.isEmpty) return null;
      final file = File(path);
      return await file.exists() ? file : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Automatically assesses sharpness, brightness/contrast, and resolution,
  /// applying only the OpenCV enhancement stages needed for OCR.
  Future<OcrEnhancementResult?> enhanceForOcr({
    required File image,
    required File output,
    bool autoEnhance = true,
    bool forceIllumination = false,
    double clipLimit = 2.4,
  }) async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'enhanceForOcr',
        {
          'imagePath': image.path,
          'outputPath': output.path,
          'autoEnhance': autoEnhance,
          'forceIllumination': forceIllumination,
          'clipLimit': clipLimit,
        },
      );
      final parsed = OcrEnhancementResult.fromMap(raw);
      if (parsed == null) return null;
      if (parsed.enhanced && !await parsed.file.exists()) return null;
      return parsed;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Applies Lab-space CLAHE illumination correction to improve OCR under
  /// uneven shadows, glare, or low-light conditions.
  Future<File?> correctIllumination({
    required File image,
    required File output,
    double clipLimit = 2.4,
  }) async {
    if (!Platform.isAndroid) return null;
    try {
      final path = await _channel.invokeMethod<String>('correctIllumination', {
        'imagePath': image.path,
        'outputPath': output.path,
        'clipLimit': clipLimit,
      });
      if (path == null || path.isEmpty) return null;
      final file = File(path);
      return await file.exists() ? file : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Rectifies a 4-corner perspective-warped region into a flat rectangle.
  Future<File?> deskewPerspective({
    required File image,
    required List<({double x, double y})> quad,
    required File output,
  }) async {
    if (!Platform.isAndroid || quad.length != 4) return null;
    try {
      final path = await _channel.invokeMethod<String>('deskewPerspective', {
        'imagePath': image.path,
        'outputPath': output.path,
        'quad': [
          for (final pt in quad) [pt.x, pt.y],
        ],
      });
      if (path == null || path.isEmpty) return null;
      final file = File(path);
      return await file.exists() ? file : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
