import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'package:ocr_service/ocr_service.dart';
import 'package:design_system/design_system.dart';
import 'package:localization/localization.dart';

class LiveOcrPage extends StatefulWidget {
  const LiveOcrPage({
    super.key,
    required this.recognize,
    required this.translate,
    required this.cancelTranslation,
    required this.textDirection,
  });

  final Future<OcrResult> Function(File) recognize;
  final Future<List<String>> Function(List<OcrLine>) translate;
  final Future<void> Function() cancelTranslation;
  final TextDirection textDirection;

  @override
  State<LiveOcrPage> createState() => _LiveOcrPageState();
}

class _LiveOcrPageState extends State<LiveOcrPage> with WidgetsBindingObserver {
  static const _camera = MethodChannel('app.lingora/live_camera');
  final _cache = <String, String>{};
  var _tracks = <TrackedOcrLine>[];
  Timer? _next;
  int _generation = 0;
  int? _texture;
  int _quarterTurns = 0;
  double _aspect = 9 / 16;
  Uint8List? _frame;
  List<int>? _frameSignature;
  OcrResult? _result;
  bool _paused = false;
  bool _analyzing = false;
  bool? _landscape;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  bool _active(int generation) => mounted && generation == _generation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
  }

  Future<void> _start() async {
    final generation = ++_generation;
    setState(() {
      _paused = false;
      _texture = null;
      _frame = null;
      _frameSignature = null;
      _result = null;
      _tracks = const [];
      _error = null;
    });
    try {
      final preview = await _camera.invokeMapMethod<String, int>('start');
      if (!_active(generation)) return;
      if (preview == null) throw StateError('相机没有返回预览。');
      setState(() {
        _texture = preview['textureId'];
        _quarterTurns = preview['quarterTurns'] ?? 0;
        _aspect = preview['width']! / preview['height']!;
      });
      _schedule(generation, const Duration(milliseconds: 450));
    } catch (error) {
      if (_active(generation)) _pause(error: '打开相机失败 · $error');
    }
  }

  void _schedule(int generation, Duration delay) {
    _next?.cancel();
    _next = Timer(delay, () => unawaited(_scan(generation)));
  }

  Future<void> _scan(int generation) async {
    if (!_active(generation)) return;
    if (_analyzing) {
      _schedule(generation, const Duration(milliseconds: 150));
      return;
    }
    _analyzing = true;
    final elapsed = Stopwatch()..start();
    try {
      final snapshot = await _camera.invokeMethod<Object>('snapshot');
      if (!_active(generation)) return;
      late final Uint8List image;
      List<int>? signature;
      if (snapshot is Uint8List) {
        image = snapshot;
      } else if (snapshot is Map) {
        final rawImage = snapshot['image'];
        if (rawImage is! Uint8List) {
          throw StateError('相机没有返回取景画面。');
        }
        image = rawImage;
        final rawSignature = snapshot['signature'];
        if (rawSignature is List) signature = rawSignature.cast<int>();
      } else {
        throw StateError('相机没有返回取景画面。');
      }
      final unchanged =
          listEquals(image, _frame) ||
          (signature != null &&
              _frameSignature != null &&
              frameSignatureIsSimilar(_frameSignature!, signature));
      if (_error == null && _result != null && unchanged) {
        if (!listEquals(image, _frame)) setState(() => _frame = image);
        return;
      }
      if (_frame == null) setState(() => _frame = image);
      final temporary = await (await getTemporaryDirectory()).createTemp(
        'live-ocr-',
      );
      late final OcrResult result;
      try {
        final file = await File(
          '${temporary.path}/frame.jpg',
        ).writeAsBytes(image);
        if (!_active(generation)) return;
        result = await widget.recognize(file);
      } finally {
        try {
          await temporary.delete(recursive: true);
        } on FileSystemException {
          // The OS can reclaim orphaned cache files.
        }
      }
      if (!_active(generation)) return;
      final missing = <String, OcrLine>{};
      for (final line in result.lines) {
        final key = normalizedOcrText(line.text);
        if (key.isNotEmpty && !_cache.containsKey(key)) {
          missing.putIfAbsent(key, () => line);
        }
      }
      setState(() {
        _result = result;
        _frame = image;
        _frameSignature = signature;
        _tracks = trackOcrLines(previous: _tracks, current: result.lines);
        _error = null;
      });
      if (missing.isNotEmpty) {
        final lines = missing.values.toList();
        final translated = await widget.translate(lines);
        if (!_active(generation)) return;
        setState(() {
          for (final (index, line) in lines.indexed) {
            if (translated[index].trim().isNotEmpty) {
              _cache[normalizedOcrText(line.text)] = translated[index];
            }
          }
          while (_cache.length > 256) {
            _cache.remove(_cache.keys.first);
          }
        });
      }
    } on PlatformException catch (error) {
      if (_active(generation)) {
        if (error.code == 'camera') {
          _pause(error: error.message ?? '取景已停止。');
        } else {
          setState(() => _error = '取景识别失败 · ${error.message ?? error.code}');
        }
      }
    } catch (error) {
      if (_active(generation)) setState(() => _error = '取景识别失败 · $error');
    } finally {
      _analyzing = false;
      if (_active(generation)) {
        _schedule(
          generation,
          Duration(
            milliseconds: (elapsed.elapsedMilliseconds ~/ 2).clamp(450, 2200),
          ),
        );
      }
    }
  }

  void _stop() {
    _generation++;
    _next?.cancel();
    unawaited(widget.cancelTranslation());
    unawaited(_camera.invokeMethod<void>('stop'));
  }

  void _pause({String? error}) {
    _stop();
    setState(() {
      _paused = true;
      _texture = null;
      _error = error;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && !_paused) _pause();
  }

  @override
  void didChangeMetrics() {
    final size = View.of(context).physicalSize;
    final landscape = size.width > size.height;
    if (_landscape == landscape) return;
    _landscape = landscape;
    if (!_paused && _texture != null) unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return LingoraBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('实时取景翻译')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: _aspect,
                  child: LayoutBuilder(
                    builder: (context, constraints) => Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.hardEdge,
                      children: [
                        const ColoredBox(color: Colors.black),
                        if (_texture case final texture?)
                          RotatedBox(
                            quarterTurns: _quarterTurns,
                            child: Texture(textureId: texture),
                          ),
                        if (_paused && _frame != null)
                          Image.memory(_frame!, fit: BoxFit.fill),
                        if (result != null)
                          for (final track in _tracks)
                            if (_translationFor(track.line)
                                case final translation?)
                              _overlay(
                                track.line,
                                translation,
                                result,
                                constraints.biggest,
                                stale: track.misses > 0,
                              ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Text(
                    _error ??
                        (_paused
                            ? '取景已暂停'
                            : _texture == null
                            ? '正在打开相机…'
                            : '正在取景'),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _paused
                        ? () => unawaited(_start())
                        : _texture == null
                        ? null
                        : _pause,
                    icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
                    label: Text(_paused ? '继续取景' : '暂停取景'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  String? _translationFor(OcrLine line) => _cache[normalizedOcrText(line.text)];

  Widget _overlay(
    OcrLine line,
    String text,
    OcrResult result,
    Size canvas, {
    required bool stale,
  }) {
    final rect = Rect.fromLTRB(
      line.left * canvas.width / result.width,
      line.top * canvas.height / result.height,
      line.right * canvas.width / result.width,
      line.bottom * canvas.height / result.height,
    );
    final bounds = rect
        .inflate((rect.height * 0.4).clamp(2.0, 14.0))
        .intersect(Offset.zero & canvas);
    return Positioned.fromRect(
      key: ValueKey(line.id),
      rect: bounds,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 120),
        opacity: 1,
        child: Semantics(
          button: true,
          label: UiText.translateCurrent(
            stale ? '译文，待更新：$text。查看原文和完整译文' : '译文，正在跟踪：$text。查看原文和完整译文',
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => unawaited(_showTranslation(line, text)),
            child: Transform.rotate(
              angle: line.radians,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: stale
                      ? const Color(0xff3b2a12)
                      : const Color(0xff102a3a),
                  border: Border.all(
                    color: stale
                        ? const Color(0xfff59e0b)
                        : const Color(0xff2dd4bf),
                    width: stale ? 2 : 1.5,
                  ),
                  borderRadius: BorderRadius.circular(4),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 4,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(
                        left: widget.textDirection == TextDirection.rtl
                            ? 6
                            : stale
                            ? 52
                            : 6,
                        right: widget.textDirection == TextDirection.rtl
                            ? stale
                                  ? 52
                                  : 6
                            : 6,
                      ),
                      child: Align(
                        alignment: widget.textDirection == TextDirection.rtl
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Text(
                          text,
                          textDirection: widget.textDirection,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: (bounds.height * 0.68).clamp(13, 28),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (stale)
                      Positioned(
                        top: 2,
                        right: 2,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xfff59e0b),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.refresh,
                                size: 11,
                                color: Color(0xff1c1305),
                              ),
                              SizedBox(width: 2),
                              Text(
                                '待更新',
                                style: TextStyle(
                                  color: Color(0xff1c1305),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showTranslation(OcrLine line, String text) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('完整译文'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('原文'),
              SelectableText(line.text),
              const SizedBox(height: 12),
              const Text('译文'),
              SelectableText(text, textDirection: widget.textDirection),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}
