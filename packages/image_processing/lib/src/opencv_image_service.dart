import 'dart:io';

import 'package:flutter/services.dart';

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
