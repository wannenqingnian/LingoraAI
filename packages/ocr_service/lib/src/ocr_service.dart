import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'package:platform_interface/platform_interface.dart';

class OcrPoint {
  const OcrPoint(this.x, this.y);

  final double x;
  final double y;
}

class OcrLine {
  const OcrLine({
    required this.id,
    required this.text,
    required this.language,
    required this.confidence,
    required this.background,
    required this.points,
    required this.angleDegrees,
    required this.readingOrder,
    required this.paragraphIndex,
    required this.textDirection,
    this.textModel,
  });

  final String id;
  final String text;
  final String language;
  final double confidence;
  final String background;
  final List<OcrPoint> points;
  final double angleDegrees;
  final int readingOrder;
  final int paragraphIndex;
  final String textDirection;
  final String? textModel;

  double get left => points.map((point) => point.x).reduce(_minimum);
  double get top => points.map((point) => point.y).reduce(_minimum);
  double get right => points.map((point) => point.x).reduce(_maximum);
  double get bottom => points.map((point) => point.y).reduce(_maximum);
  double get centerX =>
      points.map((point) => point.x).reduce((a, b) => a + b) / points.length;
  double get centerY =>
      points.map((point) => point.y).reduce((a, b) => a + b) / points.length;
  double get radians => angleDegrees * math.pi / 180;

  static double _minimum(double left, double right) =>
      left < right ? left : right;
  static double _maximum(double left, double right) =>
      left > right ? left : right;
}

class OcrResult {
  const OcrResult({
    required this.width,
    required this.height,
    required this.lines,
    required this.modelFamily,
    required this.modelVersion,
    required this.engine,
  });

  final int width;
  final int height;
  final List<OcrLine> lines;
  final String modelFamily;
  final String modelVersion;
  final String engine;

  String get text => lines.map((line) => line.text).join('\n');

  OcrResult offsetToImage({
    required int imageWidth,
    required int imageHeight,
    required int left,
    required int top,
  }) => OcrResult(
    width: imageWidth,
    height: imageHeight,
    lines: [
      for (final line in lines)
        OcrLine(
          id: line.id,
          text: line.text,
          language: line.language,
          confidence: line.confidence,
          background: line.background,
          points: [
            for (final point in line.points)
              OcrPoint(point.x + left, point.y + top),
          ],
          angleDegrees: line.angleDegrees,
          readingOrder: line.readingOrder,
          paragraphIndex: line.paragraphIndex,
          textDirection: line.textDirection,
          textModel: line.textModel,
        ),
    ],
    modelFamily: modelFamily,
    modelVersion: modelVersion,
    engine: engine,
  );
}

final class AndroidOcrService {
  const AndroidOcrService();

  static const _channel = MethodChannel('app.lingora/ocr');

  Future<OcrResult> recognize({
    required File detector,
    required File recognizer,
    required File classifier,
    required File image,
  }) async {
    final json = await InferenceRuntime.schedule(
      InferenceTaskKind.ocr,
      () => _channel.invokeMethod<String>('recognizePpOcr', {
        'detectorPath': detector.path,
        'recognizerPath': recognizer.path,
        'classifierPath': classifier.path,
        'imagePath': image.path,
      }),
    );
    if (json == null || json.isEmpty) {
      throw StateError('OCR 没有返回可用结果。');
    }
    return _parseResult(json);
  }

  Future<OcrResult> recognizeSystem(File image) async {
    final json = await InferenceRuntime.schedule(
      InferenceTaskKind.ocr,
      () => _channel.invokeMethod<String>('recognizeVision', {
        'imagePath': image.path,
      }),
    );
    if (json == null || json.isEmpty) {
      throw StateError('系统 OCR 没有返回可用结果。');
    }
    return _parseResult(json);
  }

  OcrResult _parseResult(String json) {
    final decoded = jsonDecode(json) as Map<String, dynamic>;
    final lines = [
      for (final raw in decoded['lines'] as List)
        _parseLine((raw as Map).cast()),
    ];
    return OcrResult(
      width: decoded['width'] as int,
      height: decoded['height'] as int,
      lines: lines,
      modelFamily: decoded['modelFamily'] as String? ?? 'PP-OCRv6 Small',
      modelVersion: decoded['modelVersion'] as String? ?? '3.10.0',
      engine: decoded['engine'] as String? ?? 'onnxruntime',
    );
  }

  static OcrLine _parseLine(Map<String, dynamic> json) => OcrLine(
    id: json['id'] as String? ?? 'line-${json.hashCode}',
    text: json['text'] as String,
    language: json['language'] as String? ?? 'auto',
    confidence: (json['confidence'] as num).toDouble(),
    background: json['background'] as String,
    angleDegrees: (json['angle'] as num?)?.toDouble() ?? 0,
    readingOrder: json['readingOrder'] as int? ?? 0,
    paragraphIndex: json['paragraph'] as int? ?? 0,
    textDirection: json['textDirection'] as String? ?? 'auto',
    points: [
      for (final point in json['points'] as List)
        OcrPoint(
          ((point as Map)['x'] as num).toDouble(),
          (point['y'] as num).toDouble(),
        ),
    ],
  );
}

final class MobileMediaService {
  const MobileMediaService();

  static const _media = MethodChannel('app.lingora/media');
  static const _permissions = MethodChannel('app.lingora/permissions');

  Future<String> normalize(String path) async {
    final result = await _media.invokeMethod<String>('normalizeImage', {
      'path': path,
    });
    if (result == null || result.isEmpty) {
      throw StateError('图片标准化失败。');
    }
    return result;
  }

  Future<void> requestCameraPermission() async {
    final granted =
        await _permissions.invokeMethod<bool>('requestCamera') ?? false;
    if (!granted) throw const FileSystemException('相机权限被拒绝。');
  }

  Future<String> capture() async {
    await requestCameraPermission();
    final result = await _media.invokeMethod<String>('captureImage');
    if (result == null || result.isEmpty) {
      throw StateError('相机没有返回图片。');
    }
    return result;
  }

  Future<void> saveImage(String path) =>
      _media.invokeMethod<void>('saveImage', {'path': path});

  Future<void> shareImage(String path) =>
      _media.invokeMethod<void>('shareImage', {'path': path});
}
