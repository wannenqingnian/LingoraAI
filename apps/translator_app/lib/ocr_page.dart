import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide InputDecoration, Text, Tooltip;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'package:model_manager/model_manager.dart';
import 'package:translation_memory/translation_memory.dart';
import 'package:local_database/local_database.dart';
import 'package:localization/localization.dart';
import 'live_ocr_page.dart';
import 'package:inference_scheduler/inference_scheduler.dart';
import 'package:model_registry/model_registry.dart';
import 'package:image_processing/image_processing.dart';
import 'package:ocr_service/ocr_service.dart';
import 'package:asr_service/asr_service.dart';
import 'package:app_core/app_core.dart';
import 'package:tts_service/tts_service.dart';
import 'package:design_system/design_system.dart';

class OcrPage extends StatefulWidget {
  const OcrPage({
    super.key,
    required this.engine,
    required this.translationModel,
    required this.translationModelFile,
    required this.store,
    required this.languages,
    required this.source,
    required this.target,
    required this.preferences,
    required this.incognito,
  });

  final LocalEngine engine;
  final TranslationModel translationModel;
  final File translationModelFile;
  final HistoryStore store;
  final Map<String, String> languages;
  final String source;
  final String target;
  final TranslationPreferences preferences;
  final bool incognito;

  @override
  State<OcrPage> createState() => _OcrPageState();
}

enum _ImageViewMode { translation, original, comparison }

class _BatchImage {
  _BatchImage(this.name);

  final String name;
  File? image;
  OcrResult? result;
  List<String> translations = const [];
  Map<int, Rect> regions = const {};
  String? error;
}

class _OcrPageState extends State<OcrPage> with WidgetsBindingObserver {
  final _ocr = const AndroidOcrService();
  final _media = const MobileMediaService();
  final _openCv = const OpenCvImageService();
  final _captureKey = GlobalKey();
  final _zoom = TransformationController();
  OcrModelPack? _pack;
  VisualOcrModel? _visualModel;
  bool _visualInstalled = false;
  bool _openCvAvailable = false;
  bool _useInpainting = true;
  bool _autoEnhanceClarity = true;
  bool _illuminationCorrection = false;
  var _recognitionMode = OcrRecognitionMode.fast;
  OcrResult? _result;
  File? _image;
  File? _inpaintedImage;
  List<String> _translations = const [];
  final _regionOverrides = <int, Rect>{};
  final _batch = <_BatchImage>[];
  int? _batchTotal;
  int? _batchIndex;
  StreamIterator<String>? _translation;
  ModelDownloader? _transfer;
  final _tts = const AndroidSpeechService();
  late final TtsPlaybackController _playback;
  TtsPreferences? _ttsPreferences;
  bool _ttsPlaying = false;
  bool _ttsPaused = false;
  bool _busy = false;
  var _imageViewMode = _ImageViewMode.translation;
  var _comparisonFraction = 0.5;
  bool _paused = false;
  String? _status;
  double _progress = 0;

  bool get _working => _busy || _batchTotal != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _playback = TtsPlaybackController(
      _tts,
      onStateChanged: (playing, paused) {
        if (mounted) {
          setState(() {
            _ttsPlaying = playing;
            _ttsPaused = paused;
          });
        }
      },
      onError: (error) {
        if (mounted) setState(() => _status = speechPlaybackError(error));
      },
    );
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final pack = await OcrModelPack.load();
      final ttsPreferences = await widget.store.ttsPreferences();
      if (mounted) {
        setState(() {
          _pack = pack;
          _ttsPreferences = ttsPreferences;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = '无法读取 OCR 模型清单 · $error');
    }
    if (!Platform.isAndroid || !mounted) return;
    final openCvReady = await _openCv.isAvailable();
    if (mounted) {
      setState(() => _openCvAvailable = openCvReady);
    }
    try {
      final model = await VisualOcrModel.load();
      final installed = await model.isInstalled();
      if (mounted) {
        setState(() {
          _visualModel = model;
          _visualInstalled = installed;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = '无法读取 AI OCR 资源 · $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _transfer?.pause();
      if (mounted && _transfer != null) {
        setState(() {
          _paused = true;
          _status = '下载已暂停，可返回后继续。';
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _transfer?.pause();
    _zoom.dispose();
    unawaited(_playback.stop());
    unawaited(_translation?.cancel());
    super.dispose();
  }

  Future<void> _chooseGallery({
    bool selectArea = false,
    bool batch = false,
  }) async {
    try {
      final selection = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: batch,
      );
      if (!mounted || selection == null) return;
      if (batch) return await _processBatch(selection.files);
      final path = selection.files.single.path;
      if (path == null) return;
      final normalized = await _media.normalize(path);
      final image = File(normalized);
      if (selectArea) {
        await _selectArea(image);
      } else {
        await _processImage(image);
      }
    } catch (error) {
      if (mounted) setState(() => _status = '读取相册图片失败 · $error');
    }
  }

  Future<void> _processBatch(List<PlatformFile> files) async {
    if (_working || _pack == null || files.isEmpty) return;
    setState(() {
      _batch.clear();
      _batchIndex = null;
      _batchTotal = files.length;
      _image = null;
      _result = null;
      _translations = const [];
      _status = null;
    });
    for (final file in files) {
      final item = _BatchImage(file.name);
      try {
        final path = file.path;
        if (path == null) throw StateError('图片不可读取。');
        final image = File(await _media.normalize(path));
        if (!mounted) return;
        if (await _processImage(image, batch: true)) {
          item.image = image;
          item.result = _result;
          item.translations = _translations;
        } else {
          item.error = _status ?? '图片翻译失败。';
        }
      } catch (error) {
        item.error = '读取图片失败 · $error';
      }
      if (!mounted) return;
      setState(() => _batch.add(item));
    }
    final first = _batch.indexWhere((item) => item.error == null);
    _showBatchImage(first < 0 ? 0 : first);
  }

  void _showBatchImage(int index) {
    if (_batchIndex case final previous?) {
      _batch[previous].translations = _translations;
      _batch[previous].regions = Map.of(_regionOverrides);
    }
    final item = _batch[index];
    _zoom.value = Matrix4.identity();
    setState(() {
      _batchTotal = null;
      _batchIndex = index;
      _image = item.image;
      _result = item.result;
      _translations = item.translations;
      _regionOverrides
        ..clear()
        ..addAll(item.regions);
      _imageViewMode = _ImageViewMode.translation;
      _comparisonFraction = 0.5;
      _status = item.error;
    });
  }

  Future<void> _captureCamera() async {
    try {
      final path = await _media.capture();
      await _processImage(File(path));
    } catch (error) {
      if (mounted) setState(() => _status = '相机失败 · $error');
    }
  }

  Future<void> _openLiveCamera() async {
    final pack = _pack;
    if (pack == null || _working) return;
    setState(() => _busy = true);
    try {
      if (!await pack.isInstalled()) {
        throw StateError('请先安装 OCR 资源。');
      }
      await _media.requestCameraPermission();
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => LiveOcrPage(
            recognize: (file) => _recognizeAndroid(pack, file),
            translate: _translateLines,
            cancelTranslation: () async {
              await _translation?.cancel();
            },
            textDirection:
                languageDirection(widget.target) ?? TextDirection.ltr,
          ),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _status = '无法开始实时取景 · $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<OcrResult> _recognizeAndroid(OcrModelPack pack, File file) async {
    final detector = pack.role('det')!;
    final recognizer = pack.role('rec')!;
    final classifier = pack.role('cls')!;
    return _ocr.recognize(
      detector: await pack.file(detector),
      recognizer: await pack.file(recognizer),
      classifier: await pack.file(classifier),
      image: file,
    );
  }

  Future<void> _selectArea(File source) async {
    if (!mounted || _busy) return;
    final codec = await ui.instantiateImageCodec(await source.readAsBytes());
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        if (!mounted || _busy) return;
        const initial = Rect.fromLTWH(0.1, 0.25, 0.8, 0.5);
        final selection = await showDialog<Rect>(
          context: context,
          builder: (_) => OcrRegionEditor(
            image: Image.file(source, fit: BoxFit.fill),
            aspectRatio: image.width / image.height,
            angle: 0,
            original: initial,
            initial: initial,
            selectForRecognition: true,
          ),
        );
        if (!mounted || selection == null) return;
        await _processImage(source, decoded: image, selection: selection);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  Future<bool> _processImage(
    File image, {
    ui.Image? decoded,
    Rect? selection,
    bool batch = false,
  }) async {
    final pack = _pack;
    if (!mounted || pack == null || _busy) return false;
    _zoom.value = Matrix4.identity();
    setState(() {
      if (!batch) {
        _batch.clear();
        _batchIndex = null;
      }
      _busy = true;
      _status = '正在检测文字并执行 PP-OCRv6 识别…';
      _image = image;
      _result = null;
      _translations = const [];
      _regionOverrides.clear();
      _imageViewMode = _ImageViewMode.translation;
      _comparisonFraction = 0.5;
      _progress = 0;
    });
    Directory? staging;
    try {
      var input = image;
      Offset? cropOrigin;
      if (decoded != null && selection != null) {
        final bounds =
            Rect.fromLTRB(
              (selection.left * decoded.width).floorToDouble(),
              (selection.top * decoded.height).floorToDouble(),
              (selection.right * decoded.width).ceilToDouble(),
              (selection.bottom * decoded.height).ceilToDouble(),
            ).intersect(
              Rect.fromLTWH(
                0,
                0,
                decoded.width.toDouble(),
                decoded.height.toDouble(),
              ),
            );
        if (bounds.width < 8 || bounds.height < 8) {
          throw StateError('选区太小，请扩大文字区域。');
        }
        staging = await (await getTemporaryDirectory()).createTemp(
          'ocr-selection-',
        );
        input = File('${staging.path}/selection.png');
        // Limit PP-OCR's extra magnification on small crops, keeping wider
        // selections at their original detection scale.
        final detectorSide = math.min(
          736,
          math.min(decoded.width, decoded.height),
        );
        final padCrop =
            Platform.isAndroid && bounds.shortestSide * 2 < detectorSide;
        final minimumSide = padCrop ? detectorSide : 1;
        final width = math.max(minimumSide, bounds.width.toInt());
        final height = math.max(minimumSide, bounds.height.toInt());
        final inset = Offset(
          (width - bounds.width.toInt()) ~/ 2 * 1.0,
          (height - bounds.height.toInt()) ~/ 2 * 1.0,
        );
        cropOrigin = bounds.topLeft - inset;
        final recorder = ui.PictureRecorder();
        Canvas(recorder)
          ..drawColor(Colors.white, BlendMode.src)
          ..drawImageRect(decoded, bounds, inset & bounds.size, Paint());
        final picture = recorder.endRecording();
        try {
          final cropped = await picture.toImage(width, height);
          try {
            final data = await cropped.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (data == null) throw StateError('无法生成选区图像。');
            await input.writeAsBytes(
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            );
          } finally {
            cropped.dispose();
          }
        } finally {
          picture.dispose();
        }
      }
      OcrResult result;
      var visualFallback = false;
      String? clarityNotice;
      if (Platform.isAndroid) {
        if (!await pack.isInstalled()) {
          throw StateError('请先在模型管理中安装 OCR 资源。');
        }
        var ocrInput = input;
        var ocrScaleFactor = 1.0;
        if (_openCvAvailable &&
            (_autoEnhanceClarity || _illuminationCorrection)) {
          if (mounted) {
            setState(
              () => _status = _illuminationCorrection
                  ? '正在执行 OpenCV 光照校正与清晰度增强…'
                  : '正在检测图像清晰度…',
            );
          }
          staging ??= await (await getTemporaryDirectory()).createTemp(
            'ocr-opencv-',
          );
          final enhancement = await _openCv.enhanceForOcr(
            image: input,
            output: File('${staging.path}/enhanced.png'),
            autoEnhance: _autoEnhanceClarity,
            forceIllumination: _illuminationCorrection,
          );
          if (enhancement != null) {
            if (enhancement.enhanced) {
              ocrInput = enhancement.file;
              ocrScaleFactor = enhancement.scaleFactor;
            }
            if (enhancement.isSeverelyBlurry) {
              clarityNotice = '图片较模糊，已自动增强；若识别有误建议靠近重拍。';
            } else if (enhancement.enhanced) {
              clarityNotice = '已自动执行 OpenCV 增强（${enhancement.describeStepsZh()}）。';
            }
          }
        }
        result = await _recognizeAndroid(pack, ocrInput);
        if (ocrScaleFactor > 1.01) {
          result = OcrResult(
            width: (result.width / ocrScaleFactor).round().clamp(1, 100000),
            height: (result.height / ocrScaleFactor).round().clamp(1, 100000),
            lines: [
              for (final line in result.lines)
                OcrLine(
                  id: line.id,
                  text: line.text,
                  language: line.language,
                  confidence: line.confidence,
                  background: line.background,
                  points: [
                    for (final pt in line.points)
                      OcrPoint(pt.x / ocrScaleFactor, pt.y / ocrScaleFactor),
                  ],
                  angleDegrees: line.angleDegrees,
                  readingOrder: line.readingOrder,
                  paragraphIndex: line.paragraphIndex,
                  textDirection: line.textDirection,
                ),
            ],
            modelFamily: result.modelFamily,
            modelVersion: result.modelVersion,
            engine: result.engine,
          );
        }
        final visualModel = _visualModel;
        if (mounted &&
            _visualInstalled &&
            visualModel != null &&
            visualOcrRegions(result, _recognitionMode).isNotEmpty) {
          setState(() => _status = '正在用 GLM-OCR 复核文字…');
          try {
            staging ??= await (await getTemporaryDirectory()).createTemp(
              'ocr-vision-',
            );
            final refined = await visualModel.refine(
              input,
              result,
              _recognitionMode,
              staging,
            );
            visualFallback = identical(refined, result);
            result = refined;
          } catch (_) {
            if (_recognitionMode == OcrRecognitionMode.precise) rethrow;
            visualFallback = true;
          }
        }
      } else if (Platform.isIOS) {
        result = await _ocr.recognizeSystem(input);
      } else {
        throw UnsupportedError('当前平台尚未接入 OCR 原生通道。');
      }
      if (!mounted) return false;
      if (cropOrigin != null && decoded != null) {
        result = result.offsetToImage(
          imageWidth: decoded.width,
          imageHeight: decoded.height,
          left: cropOrigin.dx.toInt(),
          top: cropOrigin.dy.toInt(),
        );
      }
      if (result.lines.isEmpty) {
        throw StateError('图片中没有识别到文字。');
      }
      final layoutItems = [
        for (var i = 0; i < result.lines.length; i++)
          OcrLayoutItem(
            index: i,
            text: result.lines[i].text,
            points: [
              for (final pt in result.lines[i].points) Offset(pt.x, pt.y),
            ],
            angleDegrees: result.lines[i].angleDegrees,
            textDirection: result.lines[i].textDirection,
          ),
      ];
      final orderedIndices = OcrLayoutEngine.orderMultiColumn(
        layoutItems,
        imageWidth: result.width.toDouble(),
      );
      result = OcrResult(
        width: result.width,
        height: result.height,
        lines: [for (final idx in orderedIndices) result.lines[idx]],
        modelFamily: result.modelFamily,
        modelVersion: result.modelVersion,
        engine: result.engine,
      );
      File? inpainted;
      if (Platform.isAndroid && _useInpainting && _openCvAvailable) {
        if (mounted) setState(() => _status = '正在使用 OpenCV 修复背景…');
        final tempDir = await getTemporaryDirectory();
        final outFile = File(
          '${tempDir.path}/lingora_inpaint_${DateTime.now().microsecondsSinceEpoch}.png',
        );
        inpainted = await _openCv.inpaintRegions(
          image: _image ?? input,
          polygons: [
            for (final line in result.lines)
              [for (final pt in line.points) (x: pt.x, y: pt.y)],
          ],
          output: outFile,
        );
      }
      if (!mounted) return false;
      setState(() {
        _result = result;
        _inpaintedImage = inpainted;
        _translations = List.filled(result.lines.length, '');
        _status = '识别到 ${result.lines.length} 行文字，正在翻译…';
      });
      final translated = await _translateImage(result, batch: batch);
      if (mounted && translated && !batch) {
        if (visualFallback) {
          setState(() => _status = 'AI 复核未返回可用文字，已使用快速识别结果。');
        } else if (clarityNotice != null) {
          setState(() => _status = clarityNotice);
        }
      }
      return translated;
    } catch (error) {
      if (mounted) setState(() => _status = '图片识别失败 · $error');
      return false;
    } finally {
      try {
        await staging?.delete(recursive: true);
      } on FileSystemException {
        // The OS can reclaim orphaned cache files.
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<List<String>> _translateLines(
    List<OcrLine> lines, {
    void Function(List<String> buffers, int index)? onProgress,
  }) async {
    final buffers = List.filled(lines.length, '');
    var current = 0;
    final terms = await widget.store.safeGlossaryTerms(
      source: widget.source,
      target: widget.target,
    );
    final prompts = [
      for (final line in lines)
        widget.translationModel.prompt(
          widget.target,
          line.text,
          source: widget.source,
          glossary: matchingGlossary(line.text, terms),
          preferences: widget.preferences,
        ),
    ];
    final stream = StreamIterator(
      widget.engine.translatePlan(widget.translationModelFile.path, (
        segments: [for (final prompt in prompts) (before: '', text: prompt)],
        after: '',
      ), onSegment: (index) => current = index - 1).decodeText(),
    );
    _translation = stream;
    try {
      while (await stream.moveNext()) {
        buffers[current] += stream.current;
        onProgress?.call(buffers, current);
      }
      return buffers;
    } finally {
      if (identical(_translation, stream)) _translation = null;
      await stream.cancel();
    }
  }

  Future<bool> _translateImage(OcrResult result, {required bool batch}) async {
    try {
      final buffers = await _translateLines(
        result.lines,
        onProgress: (buffers, index) {
          if (!mounted) return;
          setState(() {
            _translations = List.unmodifiable(buffers);
            _status = '正在翻译第 ${index + 1} / ${buffers.length} 行…';
          });
        },
      );
      if (!mounted) return false;
      if (batch && buffers.every((text) => text.trim().isEmpty)) {
        throw StateError('图片译文为空。');
      }
      setState(() => _status = null);
      await _recordImageTranslation(result);
      if (mounted && !batch && (_ttsPreferences?.autoSpeak ?? true)) {
        unawaited(_speak(buffers.join('\n'), widget.target));
      }
      return true;
    } catch (error) {
      if (mounted) setState(() => _status = '图片翻译失败 · $error');
      return false;
    }
  }

  Future<void> _retranslateRegion(int index) async {
    final result = _result;
    if (!mounted || _busy || result == null) return;
    setState(() {
      _busy = true;
      _status = '正在重新翻译第 ${index + 1} 个文字区域…';
    });
    try {
      final translated = (await _translateLines([result.lines[index]])).single;
      if (!mounted) return;
      if (translated.trim().isEmpty) throw StateError('区域译文为空。');
      setState(() {
        _translations = List.of(_translations)..[index] = translated;
        _status = '第 ${index + 1} 个文字区域已重新翻译。';
      });
    } catch (error) {
      if (mounted) setState(() => _status = '区域翻译失败 · $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recordImageTranslation(OcrResult result) => widget.store.record(
    source: result.text,
    target: _translations.join('\n'),
    sourceLanguage: widget.source,
    targetLanguage: widget.target,
    incognito: widget.incognito,
    type: 'ocr',
  );

  Future<void> _speak(String text, String language) async {
    if (text.trim().isEmpty) return;
    final preferences = _ttsPreferences;
    await _playback.play(
      text,
      language,
      rate: preferences?.rate ?? 1,
      volume: preferences?.volume ?? 1,
      voice: preferences?.voice,
    );
  }

  Future<void> _showLine(int index) async {
    if (_batchTotal != null) return;
    final result = _result!;
    final line = result.lines[index];
    final translated = _translations[index];
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          line.textModel == null
              ? '文字区域 · ${(line.confidence * 100).round()}%'
              : '文字区域 · ${line.textModel} 复核',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('原文'),
              SelectableText(
                line.text,
                textDirection: languageDirection(widget.source),
              ),
              const SizedBox(height: 12),
              const Text('译文'),
              SelectableText(
                translated,
                textDirection: languageDirection(widget.target),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: line.text));
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('复制原文'),
          ),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: translated));
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('复制译文'),
          ),
          TextButton(
            onPressed: () => unawaited(_speak(line.text, widget.source)),
            child: const Text('朗读原文'),
          ),
          TextButton(
            onPressed: () => unawaited(_speak(translated, widget.target)),
            child: const Text('朗读译文'),
          ),
          FilledButton(
            onPressed: _busy ? null : () => Navigator.pop(context, 'translate'),
            child: const Text('重新翻译此区域'),
          ),
          TextButton(
            onPressed: _busy || translated.trim().isEmpty
                ? null
                : () => Navigator.pop(context, 'adjust'),
            child: const Text('调整译文区域'),
          ),
        ],
      ),
    );
    if (!mounted || !identical(_result, result)) return;
    if (action == 'translate') return _retranslateRegion(index);
    if (action == 'adjust') {
      final original = _originalRegion(index);
      final rect = await showDialog<Rect>(
        context: context,
        builder: (context) => OcrRegionEditor(
          image: Image.file(_image!, fit: BoxFit.fill),
          aspectRatio: result.width / result.height,
          angle: line.radians,
          original: original,
          initial: _regionOverrides[index] ?? original,
        ),
      );
      if (!mounted || !identical(_result, result) || rect == null) return;
      setState(() {
        if (rect == original) {
          _regionOverrides.remove(index);
        } else {
          _regionOverrides[index] = rect;
        }
        if (_imageViewMode == _ImageViewMode.original) {
          _imageViewMode = _ImageViewMode.translation;
        }
      });
    }
  }

  Future<void> _installPack() async {
    final pack = _pack;
    if (pack == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('下载 PP-OCRv6 Small？'),
        content: Text(
          '将从 ModelScope 下载检测、识别和方向分类三个文件，共约 '
          '${_size(pack.sizeBytes)}。图片仍只在设备端处理。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('开始下载'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _paused = false;
      _progress = 0;
      _status = '正在准备 OCR 模型下载…';
    });
    try {
      final total = pack.sizeBytes;
      var completeBytes = 0;
      for (final model in pack.files) {
        final destination = await pack.file(model);
        if (await destination.exists() &&
            await destination.length() == model.sizeBytes) {
          completeBytes += model.sizeBytes;
          continue;
        }
        final partial = await pack.partial(model);
        final transfer = ModelDownloader(
          source: model.source,
          size: model.sizeBytes,
          partial: partial,
          install: (staged) => pack.install(model, staged),
        );
        _transfer = transfer;
        final installed = await transfer.download((progress) {
          if (!mounted) return;
          setState(() {
            _progress =
                (completeBytes + progress.received).clamp(0, total) / total;
            _status = progress.verifying
                ? '正在校验 ${model.name}…'
                : '正在下载 ${model.name} · '
                      '${_size(progress.received)} / ${_size(model.sizeBytes)}';
          });
        });
        if (!installed) {
          setState(() {
            _paused = true;
            _status = 'OCR 模型下载已暂停，可继续。';
          });
          return;
        }
        if (await partial.exists()) await partial.delete();
        completeBytes += model.sizeBytes;
      }
      _transfer = null;
      if (mounted) {
        setState(() {
          _progress = 1;
          _status = 'PP-OCRv6 Small 已安装并通过 SHA-256 校验。';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = 'OCR 模型安装失败 · $error');
    } finally {
      _transfer = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  void _pauseDownload() {
    setState(() {
      _paused = true;
      _status = '正在暂停下载…';
    });
    _transfer?.pause();
  }

  Future<void> _importFiles() async {
    final pack = _pack;
    if (pack == null || _busy) return;
    try {
      final selection = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.any,
      );
      if (selection == null || !mounted) return;
      final chosen = {
        for (final file in selection.files)
          if (file.path != null) file.name.toLowerCase(): file.path!,
      };
      for (final model in pack.files) {
        final path = chosen[model.fileName.toLowerCase()];
        if (path == null) {
          throw FormatException('缺少 ${model.fileName}。');
        }
      }
      setState(() {
        _busy = true;
        _status = '正在校验并安装 OCR 模型…';
      });
      final directory = await OcrModelPack.directory();
      await directory.create(recursive: true);
      final staging = await directory.createTemp('.ocr-import-');
      try {
        for (final model in pack.files) {
          final staged = File('${staging.path}/${model.fileName}');
          File(pathFor(chosen, model)).copySync(staged.path);
          await pack.install(model, staged);
        }
        if (await staging.exists()) await staging.delete(recursive: true);
        if (mounted) {
          setState(() => _status = 'OCR 模型已安装并通过 SHA-256 校验。');
        }
      } finally {
        if (await staging.exists()) await staging.delete(recursive: true);
      }
    } catch (error) {
      if (mounted) setState(() => _status = 'OCR 模型导入失败 · $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String pathFor(Map<String, String> files, OcrModelFile model) =>
      files[model.fileName.toLowerCase()]!;

  Future<void> _importVisualModel() async {
    final model = _visualModel;
    if (model == null || _working) return;
    setState(() {
      _busy = true;
      _progress = 0;
      _status = null;
    });
    try {
      final selection = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.any,
      );
      if (selection == null || !mounted) return;
      final chosen = {
        for (final file in selection.files)
          if (file.path != null) file.name.toLowerCase(): file.path!,
      };
      const installer = CatalogArtifactInstaller();
      final artifacts = [model.model, model.projector];
      final missing = [
        for (final artifact in artifacts)
          if (!await installer.isInstalled(artifact)) artifact,
      ];
      for (final artifact in missing) {
        final name = artifact.downloadUrl.pathSegments.last;
        if (!chosen.containsKey(name.toLowerCase())) {
          throw FormatException('缺少 $name。');
        }
      }
      final staging = await (await getTemporaryDirectory()).createTemp(
        'ocr-vision-import-',
      );
      try {
        for (final artifact in missing) {
          final name = artifact.downloadUrl.pathSegments.last;
          if (mounted) setState(() => _status = '正在校验 $name…');
          final staged = await File(
            chosen[name.toLowerCase()]!,
          ).copy('${staging.path}/$name');
          await installer.install(artifact, staged);
        }
      } finally {
        await staging.delete(recursive: true);
      }
      final installed = await model.isInstalled();
      if (mounted) {
        setState(() {
          _visualInstalled = installed;
          _status = 'GLM-OCR 模型与视觉组件已安装并通过 SHA-256 校验。';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = 'AI OCR 模型导入失败 · $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<File> _renderImage() async {
    final boundary =
        _captureKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null) throw StateError('翻译图像尚未准备好。');
    final image = await boundary.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) throw StateError('无法生成 PNG 图像。');
    final temp = await getTemporaryDirectory();
    final directory = Directory('${temp.path}/ocr-exports');
    await directory.create(recursive: true);
    final file = File(
      '${directory.path}/Lingora-${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    return file;
  }

  Future<void> _saveImage() async {
    try {
      final file = await _renderImage();
      await _media.saveImage(file.path);
      if (mounted) setState(() => _status = '翻译图片已保存到相册。');
    } catch (error) {
      if (mounted) setState(() => _status = '保存图片失败 · $error');
    }
  }

  Future<void> _shareImage() async {
    try {
      final file = await _renderImage();
      await _media.shareImage(file.path);
    } catch (error) {
      if (mounted) setState(() => _status = '分享图片失败 · $error');
    }
  }

  Future<void> _copyText() async {
    final result = _result;
    if (result == null) return;
    final text = StringBuffer();
    for (var index = 0; index < result.lines.length; index++) {
      text.writeln(result.lines[index].text);
      if (index < _translations.length) text.writeln(_translations[index]);
    }
    await Clipboard.setData(ClipboardData(text: text.toString().trim()));
    if (mounted) setState(() => _status = '双语识别结果已复制。');
  }

  String _size(int bytes) {
    final mib = bytes / (1024 * 1024);
    return '${mib.toStringAsFixed(1)} MiB';
  }

  @override
  Widget build(BuildContext context) {
    final pack = _pack;
    final canRun =
        !_working &&
        Platform.isAndroid &&
        pack != null &&
        _translations.any((translation) => translation.trim().isNotEmpty);
    return LingoraBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
        title: Text(widget.incognito ? '拍照翻译 · 无痕' : '拍照翻译'),
        actions: [
          if (_ttsPlaying || _ttsPaused)
            IconButton(
              tooltip: _ttsPaused
                  ? UiText.translateCurrent('继续朗读')
                  : UiText.translateCurrent('暂停朗读'),
              onPressed: _ttsPaused ? _playback.resume : _playback.pause,
              icon: Icon(_ttsPaused ? Icons.play_arrow : Icons.pause),
            ),
          IconButton(
            tooltip: UiText.translateCurrent('重置图片缩放'),
            onPressed: _result == null
                ? null
                : () => _zoom.value = Matrix4.identity(),
            icon: const Icon(Icons.fit_screen_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (pack == null)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: LinearProgressIndicator(),
                  ),
                if (Platform.isAndroid && _visualModel != null) ...[
                  DropdownButtonFormField<OcrRecognitionMode>(
                    initialValue: _recognitionMode,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: '照片识别模式',
                      helperText: _visualInstalled
                          ? null
                          : '导入 GLM-OCR 后可启用 AI 复核',
                    ),
                    items: [
                      for (final (mode, label) in [
                        (OcrRecognitionMode.fast, '快速 · PP-OCR'),
                        (OcrRecognitionMode.precise, '高精度 · GLM-OCR 复核'),
                        (OcrRecognitionMode.smart, '智能 · 复核低置信度区域'),
                      ])
                        DropdownMenuItem(
                          value: mode,
                          enabled:
                              mode == OcrRecognitionMode.fast ||
                              _visualInstalled,
                          child: Text(label),
                        ),
                    ],
                    onChanged: _working
                        ? null
                        : (mode) {
                            if (mode != null) {
                              setState(() => _recognitionMode = mode);
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _working || !Platform.isAndroid
                          ? null
                          : _chooseGallery,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('从相册选择'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _working || !Platform.isAndroid
                          ? null
                          : () => _chooseGallery(selectArea: true),
                      icon: const Icon(Icons.crop_free),
                      label: const Text('相册选区翻译'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _working || !Platform.isAndroid
                          ? null
                          : _captureCamera,
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('拍照'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _working || !Platform.isAndroid || pack == null
                          ? null
                          : _openLiveCamera,
                      icon: const Icon(Icons.videocam_outlined),
                      label: const Text('实时取景'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _working || !Platform.isAndroid || pack == null
                          ? null
                          : () => _chooseGallery(batch: true),
                      icon: const Icon(Icons.collections_outlined),
                      label: const Text('批量翻译图片'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _working ? null : _installPack,
                      icon: Icon(_paused ? Icons.play_arrow : Icons.download),
                      label: Text(_paused ? '继续下载 OCR' : '下载/校验 OCR'),
                    ),
                    TextButton.icon(
                      onPressed: _working ? null : _importFiles,
                      icon: const Icon(Icons.file_open_outlined),
                      label: const Text('导入本地文件'),
                    ),
                    if (Platform.isAndroid &&
                        _visualModel != null &&
                        !_visualInstalled)
                      TextButton.icon(
                        onPressed: _working ? null : _importVisualModel,
                        icon: const Icon(Icons.file_open_outlined),
                        label: const Text('导入 AI OCR 模型'),
                      ),
                  ],
                ),
                if (_working || _progress > 0) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: _progress == 0 ? null : _progress,
                  ),
                  if (_transfer != null && !_paused)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _pauseDownload,
                        child: const Text('暂停下载'),
                      ),
                    ),
                ],
                if (!Platform.isAndroid)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('当前平台的 OCR 原生桥接尚未验证。'),
                  ),
                if (_batchTotal case final total?) ...[
                  const SizedBox(height: 12),
                  Text('批量翻译 · 已处理 ${_batch.length} / $total 张'),
                ],
                if (_batchIndex case final selected?) ...[
                  const SizedBox(height: 12),
                  Text(
                    '批量翻译完成 · 成功 '
                    '${_batch.where((item) => item.error == null).length} / '
                    '${_batch.length} 张',
                  ),
                  DropdownButton<int>(
                    value: selected,
                    isExpanded: true,
                    onChanged: _working
                        ? null
                        : (index) => _showBatchImage(index!),
                    items: [
                      for (final (index, item) in _batch.indexed)
                        DropdownMenuItem(
                          value: index,
                          child: Text(
                            '${index + 1}. ${item.name}'
                            '${item.error == null ? '' : ' · 失败'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ],
                if (_image != null && _result != null) ...[
                  const SizedBox(height: 16),
                  SegmentedButton<_ImageViewMode>(
                    segments: const [
                      ButtonSegment(
                        value: _ImageViewMode.translation,
                        label: Text('译文'),
                      ),
                      ButtonSegment(
                        value: _ImageViewMode.original,
                        label: Text('原图'),
                      ),
                      ButtonSegment(
                        value: _ImageViewMode.comparison,
                        label: Text('双语对照'),
                      ),
                    ],
                    selected: {_imageViewMode},
                    onSelectionChanged: (mode) =>
                        setState(() => _imageViewMode = mode.single),
                  ),
                  if (Platform.isAndroid && _openCvAvailable) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        FilterChip(
                          label: const Text('自动清晰增强'),
                          selected: _autoEnhanceClarity,
                          onSelected: _working
                              ? null
                              : (value) => setState(
                                    () => _autoEnhanceClarity = value,
                                  ),
                        ),
                        FilterChip(
                          label: const Text('OpenCV 背景修复'),
                          selected: _useInpainting,
                          onSelected: _working
                              ? null
                              : (value) =>
                                    setState(() => _useInpainting = value),
                        ),
                        FilterChip(
                          label: const Text('光照校正 (CLAHE)'),
                          selected: _illuminationCorrection,
                          onSelected: _working
                              ? null
                              : (value) => setState(
                                    () => _illuminationCorrection = value,
                                  ),
                        ),
                      ],
                    ),
                  ],
                  if (_imageViewMode == _ImageViewMode.comparison)
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Row(
                        children: [
                          const Text('原图'),
                          Expanded(
                            child: Slider(
                              value: _comparisonFraction,
                              semanticFormatterCallback: (value) =>
                                  '原图显示比例 ${(value * 100).round()}%',
                              onChanged: (value) =>
                                  setState(() => _comparisonFraction = value),
                            ),
                          ),
                          const Text('译文'),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  AspectRatio(
                    aspectRatio: _result!.width / _result!.height,
                    child: OcrImageViewport(
                      captureKey: _captureKey,
                      controller: _zoom,
                      original: Image.file(_image!, fit: BoxFit.fill),
                      originalFraction: switch (_imageViewMode) {
                        _ImageViewMode.translation => 0,
                        _ImageViewMode.original => 1,
                        _ImageViewMode.comparison => _comparisonFraction,
                      },
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final usingInpainted =
                              _useInpainting && _inpaintedImage != null;
                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.file(
                                usingInpainted ? _inpaintedImage! : _image!,
                                fit: BoxFit.fill,
                              ),
                              if (!usingInpainted)
                                for (
                                  var index = 0;
                                  index < _translations.length;
                                  index++
                                )
                                  if (_translations[index].trim().isNotEmpty)
                                    _originalMask(index, constraints.biggest),
                              for (
                                var index = 0;
                                index < _result!.lines.length;
                                index++
                              )
                                _overlayItem(
                                  index,
                                  constraints.biggest,
                                  usingInpainted: usingInpainted,
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: canRun ? _copyText : null,
                        icon: const Icon(Icons.copy_outlined),
                        label: const Text('复制双语结果'),
                      ),
                      OutlinedButton.icon(
                        onPressed: canRun ? _saveImage : null,
                        icon: const Icon(Icons.save_alt),
                        label: const Text('保存图片'),
                      ),
                      OutlinedButton.icon(
                        onPressed: canRun ? _shareImage : null,
                        icon: const Icon(Icons.share_outlined),
                        label: const Text('分享图片'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text('识别与翻译', style: Theme.of(context).textTheme.titleMedium),
                  for (var index = 0; index < _result!.lines.length; index++)
                    Card(
                      child: ListTile(
                        title: SelectableText(_result!.lines[index].text),
                        subtitle: SelectableText(
                          _translations.length > index
                              ? _translations[index]
                              : '',
                        ),
                        trailing: IconButton(
                          tooltip: UiText.translateCurrent(
                            '查看第 ${index + 1} 个文字区域',
                          ),
                          onPressed: () => unawaited(_showLine(index)),
                          icon: const Icon(Icons.open_in_new),
                        ),
                      ),
                    ),
                ],
                if (_status case final status?)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(status),
                  ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  Rect _originalRegion(int index) {
    final line = _result!.lines[index];
    return Rect.fromLTRB(
      line.left / _result!.width,
      line.top / _result!.height,
      line.right / _result!.width,
      line.bottom / _result!.height,
    );
  }

  Rect _toCanvas(Rect region, Size canvas) => Rect.fromLTWH(
    region.left * canvas.width,
    region.top * canvas.height,
    math.max(1.0, region.width * canvas.width),
    math.max(1.0, region.height * canvas.height),
  );

  Rect _maskBounds(int index, Size canvas) {
    final bounds = _toCanvas(_originalRegion(index), canvas);
    return bounds
        .inflate((bounds.height * 0.45).clamp(3.0, 18.0))
        .intersect(Offset.zero & canvas);
  }

  Widget _originalMask(int index, Size canvas) => Positioned.fromRect(
    rect: _maskBounds(index, canvas),
    child: ColoredBox(color: _color(_result!.lines[index].background)),
  );

  Widget _overlayItem(
    int index,
    Size canvas, {
    bool usingInpainted = false,
  }) {
    final line = _result!.lines[index];
    final translated = _translations[index].trim();
    final override = _regionOverrides[index];
    final rect = override == null
        ? _maskBounds(index, canvas)
        : _toCanvas(override, canvas);
    final layoutItem = OcrLayoutItem(
      index: index,
      text: line.text,
      points: [for (final pt in line.points) Offset(pt.x, pt.y)],
      angleDegrees: line.angleDegrees,
      textDirection: line.textDirection,
    );
    final vertical = OcrLayoutEngine.isVertical(layoutItem);
    final scaleX = canvas.width / math.max(1, _result!.width);
    final scaleY = canvas.height / math.max(1, _result!.height);
    final canvasPoints = [
      for (final pt in line.points) Offset(pt.x * scaleX, pt.y * scaleY),
    ];
    final transform = vertical
        ? Matrix4.identity()
        : OcrLayoutEngine.computeQuadMatrix(
            canvasPoints,
            fallbackAngleDegrees: line.angleDegrees,
          );
    final height = rect.height;
    final fontSize = vertical
        ? (rect.width * 0.72).clamp(12.0, 26.0)
        : (height * 0.62).clamp(13.0, 32.0);
    final adaptive = OcrLayoutEngine.adaptiveTextStyle(
      _color(line.background),
    );
    final displayText = vertical
        ? translated.runes.map(String.fromCharCode).join('\n')
        : translated;
    return Positioned.fromRect(
      rect: rect,
      child: Semantics(
        button: true,
        label: UiText.translateCurrent(
          translated.isEmpty
              ? '第 ${index + 1} 个文字区域尚无译文'
              : '译文：$translated。查看原文和完整译文',
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => unawaited(_showLine(index)),
          child: Transform(
            transform: transform,
            alignment: Alignment.center,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: translated.isEmpty
                    ? Colors.transparent
                    : usingInpainted
                    ? adaptive.subtleBacking
                    : const Color(0xff102a3a),
                border: translated.isEmpty || usingInpainted
                    ? null
                    : Border.all(color: const Color(0xff2dd4bf), width: 1.5),
                borderRadius: BorderRadius.circular(4),
                boxShadow: translated.isEmpty || usingInpainted
                    ? const []
                    : const [
                        BoxShadow(
                          color: Color(0x66000000),
                          blurRadius: 4,
                          offset: Offset(0, 2),
                        ),
                      ],
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: vertical ? 2 : 6,
                  vertical: vertical ? 4 : 0,
                ),
                child: Align(
                  alignment: vertical
                      ? Alignment.topCenter
                      : (line.textDirection == 'rtl' ||
                            languageDirection(widget.target) ==
                                TextDirection.rtl)
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Text(
                    displayText,
                    maxLines: vertical
                        ? math.max(1, (height / (fontSize * 1.05)).floor())
                        : math.max(1, (height / fontSize).floor()),
                    overflow: TextOverflow.ellipsis,
                    textAlign: vertical ? TextAlign.center : TextAlign.start,
                    textDirection: languageDirection(widget.target),
                    style: TextStyle(
                      color: usingInpainted ? adaptive.ink : Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: fontSize,
                      height: vertical ? 1.05 : 1.0,
                      shadows: usingInpainted
                          ? [
                              Shadow(
                                color: adaptive.shadow,
                                blurRadius: 2,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _color(String hex) {
    if (hex.length != 7 || !hex.startsWith('#')) return Colors.white;
    final value = int.tryParse(hex.substring(1), radix: 16);
    return value == null ? Colors.white : Color(0xff000000 | value);
  }
}
