import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:ffi/ffi.dart';

import 'package:model_manager/model_manager.dart';
import 'package:platform_interface/platform_interface.dart';
import 'ocr_service.dart';
import 'package:model_registry/model_registry.dart';

enum OcrRecognitionMode { fast, precise, smart }

final class VisualOcrModel {
  const VisualOcrModel(this.model, this.projector);

  static const _installer = CatalogArtifactInstaller();
  final ModelArtifact model;
  final ModelArtifact projector;

  static Future<VisualOcrModel> load() async {
    final catalog = await const ModelCatalogRepository().loadBundled();
    final model = catalog.models.singleWhere(
      (entry) => entry.id == 'glm-ocr-q8',
    );
    final projector = catalog.models.singleWhere(
      (entry) => entry.id == model.dependencies.single,
    );
    return VisualOcrModel(model, projector);
  }

  Future<bool> isInstalled() async =>
      await _installer.isInstalled(model) &&
      await _installer.isInstalled(projector);

  Future<OcrResult> refine(
    File image,
    OcrResult result,
    OcrRecognitionMode mode,
    Directory staging,
  ) async {
    final selected = visualOcrRegions(result, mode);
    if (selected.isEmpty) return result;
    final paths = await _cropRegions(image, result, selected, staging);
    if (paths.isEmpty) {
      if (mode == OcrRecognitionMode.precise) {
        throw StateError('没有可供 GLM-OCR 复核的文字区域。');
      }
      return result;
    }
    final weights = (await _installer.resourceFile(model)).path;
    final projection = (await _installer.resourceFile(projector)).path;
    final prompt = model.promptTemplate!;
    final threads = InferenceRuntimeConfiguration.inferenceThreads;
    final memory = model.recommendedMemoryBytes;
    final images = paths.values.toList();
    final recognized = await InferenceRuntime.schedule(
      InferenceTaskKind.ocr,
      () async {
        final reservation = await InferenceRuntime.reserve(
          modelId: model.id,
          memoryBytes: memory,
        );
        try {
          return await Isolate.run(
            () => _recognizeCrops(weights, projection, prompt, threads, images),
          );
        } finally {
          await reservation?.release();
        }
      },
      priority: InferencePriority.userInitiated,
    );
    if (mode == OcrRecognitionMode.precise &&
        recognized.every((text) => text == null || text.trim().isEmpty)) {
      throw StateError('GLM-OCR 未返回可用文字。');
    }
    return applyVisualOcr(result, {
      for (final (index, id) in paths.keys.indexed) id: ?recognized[index],
    });
  }
}

List<OcrLine> visualOcrRegions(OcrResult result, OcrRecognitionMode mode) {
  if (mode == OcrRecognitionMode.fast) return const [];
  if (mode == OcrRecognitionMode.precise) return result.lines;
  return result.lines.where((line) => line.confidence < 0.8).take(8).toList();
}

OcrResult applyVisualOcr(OcrResult result, Map<String, String> recognized) {
  final replacements = <String, String>{
    for (final entry in recognized.entries)
      if (entry.value.trim().isNotEmpty) entry.key: entry.value.trim(),
  };
  if (!result.lines.any((line) => replacements.containsKey(line.id))) {
    return result;
  }
  return OcrResult(
    width: result.width,
    height: result.height,
    lines: [
      for (final line in result.lines)
        if (replacements[line.id] case final text?)
          OcrLine(
            id: line.id,
            text: text,
            language: line.language,
            confidence: line.confidence,
            background: line.background,
            points: line.points,
            angleDegrees: line.angleDegrees,
            readingOrder: line.readingOrder,
            paragraphIndex: line.paragraphIndex,
            textDirection: line.textDirection,
            textModel: 'GLM-OCR',
          )
        else
          line,
    ],
    modelFamily: '${result.modelFamily} + GLM-OCR',
    modelVersion: result.modelVersion,
    engine: '${result.engine} + llama.cpp',
  );
}

Future<Map<String, String>> _cropRegions(
  File image,
  OcrResult result,
  List<OcrLine> selected,
  Directory staging,
) async {
  final codec = await ui.instantiateImageCodec(await image.readAsBytes());
  try {
    final decoded = (await codec.getNextFrame()).image;
    try {
      final widthScale = decoded.width / result.width;
      final heightScale = decoded.height / result.height;
      final paths = <String, String>{};
      for (final (index, line) in selected.indexed) {
        final bounds = ui.Rect.fromLTRB(
          line.left * widthScale,
          line.top * heightScale,
          line.right * widthScale,
          line.bottom * heightScale,
        );
        final region = bounds
            .inflate(math.min(6, bounds.height * 0.08))
            .intersect(
              ui.Rect.fromLTWH(
                0,
                0,
                decoded.width.toDouble(),
                decoded.height.toDouble(),
              ),
            );
        if (region.isEmpty) continue;
        final ratio = math.min(1.0, 1280 / region.longestSide);
        final size = ui.Size(
          (region.width * ratio).ceilToDouble(),
          (region.height * ratio).ceilToDouble(),
        );
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder)
          ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src)
          ..drawImageRect(decoded, region, ui.Offset.zero & size, ui.Paint());
        final picture = recorder.endRecording();
        try {
          final cropped = await picture.toImage(
            size.width.toInt(),
            size.height.toInt(),
          );
          try {
            final bytes = await cropped.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (bytes == null) throw StateError('无法生成 AI OCR 文字区域。');
            final file = File('${staging.path}/vision-$index.png');
            await file.writeAsBytes(
              bytes.buffer.asUint8List(
                bytes.offsetInBytes,
                bytes.lengthInBytes,
              ),
            );
            paths[line.id] = file.path;
          } finally {
            cropped.dispose();
          }
        } finally {
          picture.dispose();
        }
      }
      return paths;
    } finally {
      decoded.dispose();
    }
  } finally {
    codec.dispose();
  }
}

List<String?> _recognizeCrops(
  String model,
  String projector,
  String prompt,
  int threads,
  List<String> paths,
) {
  final library = DynamicLibrary.open('liblingora_ai.so');
  final load = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Int32),
        Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, int)
      >('lingora_ocr_load');
  final read = library
      .lookupFunction<
        Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>),
        Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>)
      >('lingora_ocr_read');
  final close = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('lingora_ocr_close');
  final error = library
      .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
        'lingora_error',
      );
  return using((arena) {
    final session = load(
      model.toNativeUtf8(allocator: arena),
      projector.toNativeUtf8(allocator: arena),
      threads,
    );
    if (session == nullptr) throw StateError(error().toDartString());
    try {
      final template = prompt.toNativeUtf8(allocator: arena);
      final results = <String?>[];
      for (final path in paths) {
        final text = read(
          session,
          path.toNativeUtf8(allocator: arena),
          template,
        );
        results.add(text == nullptr ? null : text.toDartString());
      }
      if (results.every((result) => result == null)) {
        throw StateError(error().toDartString());
      }
      return results;
    } finally {
      close(session);
    }
  });
}
