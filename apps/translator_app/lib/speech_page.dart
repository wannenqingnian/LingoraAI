import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide InputDecoration, Text, Tooltip;
import 'package:flutter/services.dart';

import 'interpretation_caption_list.dart';
import 'package:audio_processing/audio_processing.dart';
import 'package:localization/localization.dart';
import 'package:inference_scheduler/inference_scheduler.dart';
import 'package:translation_memory/translation_memory.dart';
import 'package:local_database/local_database.dart';
import 'model_catalog_page.dart';
import 'package:model_manager/model_manager.dart';
import 'package:model_registry/model_registry.dart';
import 'package:app_core/app_core.dart';
import 'package:asr_service/asr_service.dart';
import 'package:tts_service/tts_service.dart';
import 'package:design_system/design_system.dart';

class SpeechPage extends StatefulWidget {
  const SpeechPage({
    super.key,
    required this.recorder,
    required this.tts,
    required this.engine,
    required this.model,
    required this.modelFile,
    required this.languages,
    required this.source,
    required this.target,
    required this.preferences,
    required this.incognito,
    required this.store,
  });

  final AndroidAudioRecorder recorder;
  final SpeechService tts;
  final LocalEngine engine;
  final TranslationModel model;
  final File modelFile;
  final Map<String, String> languages;
  final String source;
  final String target;
  final TranslationPreferences preferences;
  final bool incognito;
  final HistoryStore store;

  @override
  State<SpeechPage> createState() => _SpeechPageState();
}

enum _SpeechMode { single, simultaneous, streaming }

class _SpeechPageState extends State<SpeechPage> with WidgetsBindingObserver {
  static const _permissions = MethodChannel('app.lingora/permissions');
  SpeechResources? _resources;
  bool _asrInstalled = false;
  bool _vadInstalled = false;
  Directory? _streamingModel;
  bool _stoppingStreaming = false;
  bool _available = false;
  bool _recording = false;
  bool _busy = false;
  bool _translating = false;
  bool _importing = false;
  bool _downloading = false;
  bool _paused = false;
  bool _continuousActive = false;
  bool _finishing = false;
  double _downloadProgress = 0;
  ModelDownloader? _asrTransfer;
  late final TtsPlaybackController _playback;
  TtsPreferences? _ttsPreferences;
  bool _ttsPlaying = false;
  bool _ttsPaused = false;
  double _level = 0;
  String? _status;
  String _transcript = '';
  String _translation = '';
  _SpeechMode _mode = _SpeechMode.single;
  final _session = InterpretationSession();
  final _transcriptController = TextEditingController();
  StreamSubscription<String>? _translationSubscription;
  final _recognizer = const AndroidSpeechRecognizer();
  final _streamingRecognizer = const AndroidStreamingSpeechRecognizer();
  final _audioEnhancement = const AudioEnhancementService();
  var _audioConfig = const AudioPreprocessingConfig();
  var _audioRoute = const AudioRouteState.fallback();
  File? _gtcrnModelFile;
  File? _punctuationModelFile;
  StreamSubscription<StreamingSpeechEvent>? _streamingSubscription;
  final _streamingQueue = Queue<String>();
  String _streamingPartial = '';
  late final Stopwatch _timer;
  Timer? _ticker;

  bool get _speechResourcesBusy =>
      _busy || _recording || _continuousActive || _downloading || _importing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Stopwatch();
    _playback = TtsPlaybackController(
      widget.tts,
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _asrTransfer?.pause();
      if (_downloading && mounted) {
        setState(() {
          _paused = true;
          _status = 'ASR 下载已暂停，可返回后继续。';
        });
      }
    }
  }

  Future<void> _load() async {
    try {
      final resources = await SpeechResources.load();
      final route = await _audioEnhancement.audioRouteStatus();
      File? gtcrnFile;
      File? punctFile;
      try {
        final catalog = await ModelCatalogRepository().loadBundled();
        const installer = CatalogArtifactInstaller();
        for (final artifact in catalog.models) {
          if (artifact.id == 'gtcrn-speech-denoiser-v1' &&
              await installer.isInstalled(artifact)) {
            gtcrnFile = await installer.resourceFile(artifact);
          } else if (artifact.id == 'ct-transformer-punct-zh-en-int8' &&
              await installer.isInstalled(artifact)) {
            final dir = await installer.resourceDirectory(artifact);
            if (await dir.exists()) {
              await for (final entity in dir.list(recursive: true)) {
                if (entity is File && entity.path.endsWith('.onnx')) {
                  punctFile = entity;
                  break;
                }
              }
            }
          }
        }
      } catch (_) {
        // Optional preprocessing models.
      }
      if (mounted) {
        setState(() {
          _audioRoute = route;
          _gtcrnModelFile = gtcrnFile;
          _punctuationModelFile = punctFile;
        });
      }
      final asr = resources.byType(SpeechResourceType.asr);
      final vad = resources.byType(SpeechResourceType.vad);
      final streaming = resources.byType(
        SpeechResourceType.asr,
        streaming: true,
      );
      final available = await widget.tts.isAvailable();
      final asrInstalled =
          asr != null && await SpeechResources.isInstalled(asr);
      final vadInstalled =
          vad != null && await SpeechResources.isInstalled(vad);
      final streamingModel =
          Platform.isAndroid &&
              streaming != null &&
              (widget.source == 'auto' ||
                  streaming.languages.contains(widget.source)) &&
              await SpeechResources.isInstalled(streaming)
          ? await SpeechResources.modelDirectory(streaming)
          : null;
      final ttsPreferences = await widget.store.ttsPreferences();
      if (mounted) {
        setState(() {
          _resources = resources;
          _available = available;
          _asrInstalled = Platform.isIOS || asrInstalled;
          _vadInstalled = Platform.isAndroid && vadInstalled;
          _streamingModel = streamingModel;
          _ttsPreferences = ttsPreferences;
        });
      }
      if (Platform.isAndroid && asrInstalled) {
        unawaited(_warmupAsr(asr));
      }
    } catch (error) {
      if (mounted) setState(() => _status = '无法读取语音资源状态 · $error');
    }
  }

  Future<void> _warmupAsr(SpeechResource asr) async {
    try {
      final model = await SpeechResources.senseVoiceModel(asr);
      final tokens = await SpeechResources.senseVoiceTokens(asr);
      await _recognizer.warmup(
        modelPath: model.path,
        tokensPath: tokens.path,
        language: widget.source == 'auto' ? 'auto' : widget.source,
      );
    } catch (_) {
      // Best-effort background warmup.
    }
  }

  Future<void> _toggleRecording() async {
    if (_mode == _SpeechMode.streaming) {
      if (_streamingSubscription == null) {
        await _startStreaming();
      } else {
        await _stopStreaming();
      }
      return;
    }
    if (_recording || _continuousActive) {
      _continuousActive = false;
      if (!_recording && mounted) {
        setState(() => _status = '分段同传已暂停。');
      }
      if (_recording) await _finishRecording();
      return;
    }
    if (_busy) return;
    if (!_available) {
      setState(() => _status = '当前平台没有可用的原生语音通道。');
      return;
    }
    if (!_asrInstalled) {
      setState(() => _status = '请先安装 ASR 模型。当前只有 VAD 和 sherpa 运行库，不能生成真实识别文本。');
      return;
    }
    if (_mode == _SpeechMode.simultaneous) _continuousActive = true;
    await _startRecording();
  }

  Future<void> _startStreaming() async {
    final model = _streamingModel;
    if (model == null || _busy || _streamingSubscription != null) return;
    setState(() {
      _busy = true;
      _status = '正在启动流式识别…';
    });
    try {
      final granted =
          await _permissions.invokeMethod<bool>('requestMicrophone') ?? false;
      if (!mounted) return;
      if (!granted) {
        _endStreaming('麦克风权限被拒绝。');
        return;
      }
      _streamingSubscription = _streamingRecognizer
          .recognize(model)
          .listen(
            (event) {
              if (!mounted) return;
              switch (event.type) {
                case 'started':
                  _timer
                    ..reset()
                    ..start();
                  _ticker = Timer.periodic(const Duration(milliseconds: 250), (
                    _,
                  ) {
                    if (mounted) setState(() {});
                  });
                  setState(() {
                    _recording = true;
                    _busy = false;
                    _status = '正在流式识别…';
                  });
                case 'partial':
                  setState(() => _streamingPartial = event.text);
                case 'final':
                  setState(() {
                    _streamingPartial = '';
                    if (event.text.trim().isNotEmpty) {
                      _streamingQueue.add(event.text);
                    }
                  });
                  _translateNextStreamingChunk();
                  if (_streamingQueue.length >= 20) {
                    unawaited(_stopStreaming(queueFull: true));
                  }
              }
            },
            onError: (Object error) => _endStreaming('流式识别失败 · $error'),
            onDone: () => _endStreaming(
              _streamingQueue.isEmpty ? '流式同传已暂停。' : '采集已暂停，正在翻译已识别片段。',
            ),
            cancelOnError: true,
          );
    } catch (error) {
      _endStreaming('流式识别启动失败 · $error');
    }
  }

  Future<void> _stopStreaming({bool queueFull = false}) async {
    if (_stoppingStreaming) return;
    setState(() {
      _stoppingStreaming = true;
      _status = queueFull ? '待翻译片段较多，正在暂停采集…' : '正在结束采集…';
    });
    try {
      await _streamingRecognizer.stop();
    } catch (error) {
      unawaited(_streamingSubscription?.cancel());
      _endStreaming('流式识别停止失败 · $error');
    }
  }

  void _endStreaming(String message) {
    _streamingSubscription = null;
    _ticker?.cancel();
    _timer.stop();
    if (!mounted) return;
    setState(() {
      _busy = _translating;
      _recording = false;
      _stoppingStreaming = false;
      _streamingPartial = '';
      _status = message;
    });
  }

  void _translateNextStreamingChunk() {
    if (!mounted ||
        _mode != _SpeechMode.streaming ||
        _translating ||
        _streamingQueue.isEmpty) {
      return;
    }
    final source = _streamingQueue.removeFirst();
    unawaited(_translate(source, captionIndex: _session.begin(source)));
  }

  Future<void> _startRecording() async {
    try {
      final granted =
          await _permissions.invokeMethod<bool>('requestMicrophone') ?? false;
      if (!granted) {
        if (mounted) setState(() => _status = '麦克风权限被拒绝。');
        return;
      }
      final vad = _resources?.byType(SpeechResourceType.vad);
      String? vadPath;
      if (_vadInstalled && vad != null) {
        vadPath = (await SpeechResources.installedFile(vad)).path;
      }
      await widget.recorder.start(vadModelPath: vadPath);
      if (_mode == _SpeechMode.single || !_timer.isRunning) {
        if (_mode == _SpeechMode.single || _session.captions.isEmpty) {
          _timer.reset();
        }
        _timer.start();
      }
      _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (!mounted) return;
        unawaited(
          widget.recorder
              .level()
              .then((level) {
                if (mounted && _recording) setState(() => _level = level);
              })
              .catchError((Object _) {}),
        );
        unawaited(
          widget.recorder
              .isRecording()
              .then((active) {
                if (mounted && _recording && !active) {
                  unawaited(_finishRecording());
                }
              })
              .catchError((Object _) {}),
        );
        setState(() {});
      });
      if (mounted) {
        setState(() {
          _recording = true;
          _busy = false;
          _status = null;
          _transcript = '';
          _translation = '';
          _level = 0;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = '无法开始录音 · $error');
    }
  }

  Future<void> _finishRecording() async {
    if (_finishing) return;
    _finishing = true;
    _ticker?.cancel();
    if (!_continuousActive) _timer.stop();
    setState(() {
      _recording = false;
      _busy = true;
      _status = '正在处理音频…';
      _level = 0;
    });
    try {
      final audio = await widget.recorder.stop();
      if (!audio.speechDetected) {
        if (_mode == _SpeechMode.simultaneous) {
          if (mounted) {
            setState(() {
              _busy = false;
              _status = _continuousActive ? '正在等待语音…' : '分段同传已暂停。';
            });
          }
          if (_continuousActive) _scheduleContinuousRestart();
          return;
        }
        throw StateError('未检测到有效语音，请靠近麦克风重试。');
      }
      if (audio.automaticStop && mounted) {
        setState(() => _status = 'Silero VAD 检测到语音结束，正在识别…');
      }
      final asr = _resources?.byType(SpeechResourceType.asr);
      if (asr == null) throw StateError('ASR 资源清单不可用。');
      final model = await SpeechResources.senseVoiceModel(asr);
      final tokens = await SpeechResources.senseVoiceTokens(asr);
      var recognizePath = audio.path;
      final gtcrnModel = _gtcrnModelFile;
      if (_audioConfig.gtcrnDenoiseEnabled && gtcrnModel != null) {
        if (mounted) setState(() => _status = '正在执行 GTCRN 语音降噪…');
        final denoised = await _audioEnhancement.denoisePcmWithGtcrn(
          modelFile: gtcrnModel,
          inputPcm: File(audio.path),
          outputPcm: File('${audio.path}.denoised.pcm'),
        );
        if (denoised != null) recognizePath = denoised.path;
      }
      if (mounted) setState(() => _status = '正在识别语音…');
      final transcript = await _recognizer.recognize(
        modelPath: model.path,
        tokensPath: tokens.path,
        audioPath: recognizePath,
        language: widget.source == 'auto' ? 'auto' : widget.source,
      );
      if (RegExp(r'^[\s.,!?;:，。！？；：、…—–-]+$').hasMatch(transcript.text)) {
        if (_mode == _SpeechMode.simultaneous) {
          if (mounted) {
            setState(() {
              _busy = false;
              _status = _continuousActive ? '正在等待语音…' : '分段同传已暂停。';
            });
          }
          if (_continuousActive) _scheduleContinuousRestart();
          return;
        }
        throw StateError('未识别到有效语音，请靠近麦克风重试。');
      }
      var finalText = transcript.text;
      if (_audioConfig.punctuationEnabled && _punctuationModelFile != null) {
        if (mounted) setState(() => _status = '正在恢复标点…');
        finalText = await _audioEnhancement.restorePunctuation(
          text: finalText,
          modelFile: _punctuationModelFile,
        );
      }
      if (!mounted) return;
      final captionIndex = _mode == _SpeechMode.simultaneous
          ? _session.begin(finalText)
          : null;
      _transcriptController.text = finalText;
      setState(() {
        _transcript = finalText;
        _status = null;
      });
      await _translate(finalText, captionIndex: captionIndex);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '录音处理失败 · $error';
        });
      }
      if (_continuousActive) _scheduleContinuousRestart();
    } finally {
      _finishing = false;
    }
  }

  void _scheduleContinuousRestart() {
    if (!mounted || !_continuousActive) return;
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 250), () async {
        if (!mounted || !_continuousActive || _recording || _busy) return;
        await _startRecording();
      }),
    );
  }

  Future<void> _translate(String text, {int? captionIndex}) async {
    if (text.trim().isEmpty || _translating) return;
    setState(() {
      _transcript = text;
      _translation = '';
      _translating = true;
      _busy = true;
      _status = '正在翻译…';
    });
    final plan = splitTranslation(text);
    final terms = await widget.store.safeGlossaryTerms(
      source: widget.source,
      target: widget.target,
    );
    try {
      await _translationSubscription?.cancel();
      if (!mounted) return;
      _translationSubscription = widget.engine
          .translatePlan(
            widget.modelFile.path,
            (
              segments: [
                for (final segment in plan.segments)
                  (
                    before: segment.before,
                    text: widget.model.prompt(
                      widget.target,
                      segment.text,
                      source: widget.source,
                      glossary: matchingGlossary(segment.text, terms),
                      preferences: widget.preferences,
                    ),
                  ),
              ],
              after: plan.after,
            ),
            onSegment: plan.segments.length > 1
                ? (index) {
                    if (mounted) {
                      setState(
                        () => _status =
                            '正在翻译第 $index / ${plan.segments.length} 段…',
                      );
                    }
                  }
                : null,
          )
          .decodeText()
          .listen(
            (chunk) {
              if (captionIndex != null) {
                _session.appendTranslation(captionIndex, chunk);
              }
              if (mounted) setState(() => _translation += chunk);
            },
            onError: (Object error) {
              _translationSubscription = null;
              if (captionIndex != null &&
                  captionIndex < _session.captions.length &&
                  !_session.captions[captionIndex].confirmed) {
                _session.discard(captionIndex);
              }
              if (mounted) {
                setState(() {
                  _translating = false;
                  _busy = false;
                  _status = '翻译失败 · $error';
                });
                _translateNextStreamingChunk();
              }
            },
            onDone: () {
              _translationSubscription = null;
              if (!mounted) return;
              if (captionIndex != null) _session.confirm(captionIndex);
              setState(() {
                _translating = false;
                _busy = false;
                _status = null;
              });
              if (captionIndex == null &&
                  (_ttsPreferences?.autoSpeak ?? true)) {
                unawaited(_speak(_translation, widget.target));
              }
              unawaited(
                widget.store.record(
                  source: text,
                  target: _translation,
                  sourceLanguage: widget.source,
                  targetLanguage: widget.target,
                  incognito: widget.incognito,
                  type: captionIndex == null ? 'speech' : 'interpretation',
                ),
              );
              if (captionIndex != null) {
                _scheduleContinuousRestart();
                _translateNextStreamingChunk();
              }
            },
            cancelOnError: true,
          );
    } catch (error) {
      if (captionIndex != null &&
          captionIndex < _session.captions.length &&
          !_session.captions[captionIndex].confirmed) {
        _session.discard(captionIndex);
      }
      if (mounted) {
        setState(() {
          _translating = false;
          _busy = false;
          _status = '翻译失败 · $error';
        });
        _translateNextStreamingChunk();
      }
    }
  }

  Future<void> _importAsr() async {
    final asr = _resources?.byType(SpeechResourceType.asr);
    if (asr == null || _importing || _busy || _recording) return;
    setState(() {
      _importing = true;
      _status = '请选择 SenseVoice 的 model.int8.onnx 和 tokens.txt。';
    });
    try {
      final selection = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.any,
      );
      if (selection == null || !mounted) return;
      PlatformFile? model;
      PlatformFile? tokens;
      for (final file in selection.files) {
        final name = file.name.toLowerCase();
        if (name == 'model.int8.onnx') model = file;
        if (name == 'tokens.txt') tokens = file;
      }
      if (model?.path == null || tokens?.path == null) {
        throw const FormatException('必须同时选择 model.int8.onnx 和 tokens.txt。');
      }
      final parent = await SpeechResources.directory();
      await parent.create(recursive: true);
      final staging = await parent.createTemp('.${asr.id}-install-');
      final destination = await SpeechResources.modelDirectory(asr);
      final backup = Directory('${destination.path}.backup');
      try {
        final stagedModel = File('${staging.path}/model.int8.onnx');
        final stagedTokens = File('${staging.path}/tokens.txt');
        await File(model!.path!).copy(stagedModel.path);
        await File(tokens!.path!).copy(stagedTokens.path);
        if (await stagedModel.length() == 0 ||
            await stagedTokens.length() == 0) {
          throw const FormatException('所选 ASR 文件为空。');
        }
        if (await backup.exists()) await backup.delete(recursive: true);
        if (await destination.exists()) await destination.rename(backup.path);
        try {
          await staging.rename(destination.path);
        } catch (_) {
          if (await backup.exists()) {
            await backup.rename(destination.path);
          }
          rethrow;
        }
        if (await backup.exists()) await backup.delete(recursive: true);
      } finally {
        if (await staging.exists()) await staging.delete(recursive: true);
      }
      final installed = await SpeechResources.isInstalled(asr);
      if (!mounted) return;
      setState(() {
        _asrInstalled = installed;
        _status = installed ? 'SenseVoice 模型已安装。' : null;
      });
    } catch (error) {
      if (mounted) setState(() => _status = '导入 ASR 模型失败 · $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _downloadAsr() async {
    final asr = _resources?.byType(SpeechResourceType.asr);
    if (asr == null ||
        asr.downloadUrl == null ||
        _downloading ||
        _importing ||
        _busy ||
        _recording) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('下载 SenseVoice ASR？'),
        content: Text(
          '将从 GitHub Releases 下载约 ${_size(asr.sizeBytes)} 的官方归档，'
          '校验 SHA-256 后只安装模型与词表。严格离线模式下不会发起请求。',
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
      _downloading = true;
      _paused = false;
      _downloadProgress = 0;
      _status = '正在准备 SenseVoice 下载…';
    });
    try {
      NetworkPolicy.requireNetwork('ASR 模型下载');
      final parent = await SpeechResources.directory();
      await parent.create(recursive: true);
      final partial = File(
        '${parent.path}/downloads/${asr.archive ?? asr.id}.part',
      );
      final transfer = ModelDownloader(
        source: Uri.parse(asr.downloadUrl!),
        size: asr.sizeBytes,
        partial: partial,
        install: (staged) => SpeechResources.installDownload(asr, staged),
      );
      _asrTransfer = transfer;
      final installed = await transfer.download((progress) {
        if (!mounted) return;
        setState(() {
          _downloadProgress = progress.received / asr.sizeBytes;
          _status = progress.verifying
              ? '正在校验 SenseVoice 归档…'
              : '正在下载 SenseVoice · '
                    '${_size(progress.received)} / ${_size(asr.sizeBytes)}';
        });
      });
      if (!installed) {
        if (mounted) {
          setState(() {
            _paused = true;
            _status = 'SenseVoice 下载已暂停，可继续。';
          });
        }
        return;
      }
      if (await partial.exists()) await partial.delete();
      final ready = await SpeechResources.isInstalled(asr);
      if (mounted) {
        setState(() {
          _asrInstalled = ready;
          _downloadProgress = 1;
          _status = ready ? 'SenseVoice 已安装并通过校验。' : null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = 'SenseVoice 下载失败 · $error');
    } finally {
      _asrTransfer = null;
      if (mounted) setState(() => _downloading = false);
    }
  }

  void _pauseAsrDownload() {
    setState(() {
      _paused = true;
      _status = '正在暂停 SenseVoice 下载…';
    });
    _asrTransfer?.pause();
  }

  String _size(int bytes) {
    const mib = 1024 * 1024;
    return bytes < mib
        ? '${(bytes / 1024).toStringAsFixed(1)} KiB'
        : '${(bytes / mib).toStringAsFixed(1)} MiB';
  }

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

  Future<void> _openStreamingResources() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ModelCatalogPage(store: widget.store)),
    );
    if (mounted) await _load();
  }

  Future<void> _importStreamingArchive() async {
    final resource = _resources?.byType(
      SpeechResourceType.asr,
      streaming: true,
    );
    if (resource == null || _importing || _busy || _recording) return;
    setState(() => _importing = true);
    Directory? staging;
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.any);
      if (picked == null || !mounted) return;
      final archive = picked.files.single;
      if (archive.path == null || archive.size != resource.sizeBytes) {
        throw const FormatException('请选择官方 X-ASR INT8 模型归档。');
      }
      final directory = await SpeechResources.directory();
      await directory.create(recursive: true);
      staging = await directory.createTemp('.streaming-asr-');
      final staged = await File(
        archive.path!,
      ).copy('${staging.path}/model.tar.bz2');
      await SpeechResources.installDownload(resource, staged);
      if (!mounted) return;
      await _load();
      if (mounted) setState(() => _status = '流式识别模型已校验并安装。');
    } catch (error) {
      if (mounted) setState(() => _status = '导入流式识别模型失败 · $error');
    } finally {
      try {
        if (staging != null) await staging.delete(recursive: true);
      } finally {
        if (mounted) setState(() => _importing = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _continuousActive = false;
    _asrTransfer?.pause();
    _ticker?.cancel();
    _transcriptController.dispose();
    unawaited(_translationSubscription?.cancel());
    unawaited(_streamingSubscription?.cancel());
    if (_recording && _mode != _SpeechMode.streaming) {
      unawaited(widget.recorder.stop());
    }
    unawaited(_playback.stop());
    super.dispose();
  }

  Future<void> _openAudioOptionsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          void refreshBoth(VoidCallback fn) {
            if (mounted) setState(fn);
            setSheetState(() {});
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '音频与语音资源',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (Platform.isAndroid) ...[
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('AEC 回声消除'),
                      subtitle: const Text('抑制外放回声与环境底噪'),
                      value: _audioConfig.aecEnabled,
                      onChanged: _recording
                          ? null
                          : (value) async {
                              final updated = _audioConfig.copyWith(
                                aecEnabled: value,
                              );
                              final route = await _audioEnhancement.configure(
                                aecEnabled: updated.aecEnabled,
                                preferBluetooth:
                                    updated.preferBluetoothHeadset,
                              );
                              refreshBoth(() {
                                _audioConfig = updated;
                                _audioRoute = route;
                              });
                            },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('蓝牙耳机优先'),
                      subtitle: Text(
                        _audioRoute.bluetoothConnected
                            ? '已连接：${_audioRoute.bluetoothDeviceName.isNotEmpty ? _audioRoute.bluetoothDeviceName : '蓝牙设备'}'
                            : '连接蓝牙耳机时优先走蓝牙麦克风',
                      ),
                      value: _audioConfig.preferBluetoothHeadset,
                      onChanged: _recording
                          ? null
                          : (value) async {
                              final updated = _audioConfig.copyWith(
                                preferBluetoothHeadset: value,
                              );
                              final route = await _audioEnhancement.configure(
                                aecEnabled: updated.aecEnabled,
                                preferBluetooth:
                                    updated.preferBluetoothHeadset,
                              );
                              refreshBoth(() {
                                _audioConfig = updated;
                                _audioRoute = route;
                              });
                            },
                    ),
                    if (_gtcrnModelFile != null)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('GTCRN 降噪'),
                        subtitle: const Text('识别前执行本地神经网络语音降噪'),
                        value: _audioConfig.gtcrnDenoiseEnabled,
                        onChanged: _recording
                            ? null
                            : (value) => refreshBoth(
                                  () => _audioConfig = _audioConfig.copyWith(
                                    gtcrnDenoiseEnabled: value,
                                  ),
                                ),
                      ),
                    if (_punctuationModelFile != null)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('标点恢复'),
                        subtitle: const Text('自动为离线识别结果补充标点'),
                        value: _audioConfig.punctuationEnabled,
                        onChanged: _recording
                            ? null
                            : (value) => refreshBoth(
                                  () => _audioConfig = _audioConfig.copyWith(
                                    punctuationEnabled: value,
                                  ),
                                ),
                      ),
                    const Divider(height: 24),
                  ],
                  Text(
                    '本地语音模型',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  _resourceTile(
                    icon: Icons.graphic_eq,
                    title: 'Silero VAD',
                    installed: _vadInstalled,
                    detail: '端点检测与静音切分',
                  ),
                  _resourceTile(
                    icon: Icons.record_voice_over,
                    title: 'ASR 识别模型',
                    installed: _asrInstalled,
                    detail: 'SenseVoice INT8',
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed:
                            _downloading || _importing || _busy || _recording
                            ? null
                            : () {
                                Navigator.of(sheetContext).pop();
                                unawaited(_downloadAsr());
                              },
                        icon: Icon(
                          _paused ? Icons.play_arrow : Icons.download_outlined,
                        ),
                        label: Text(
                          _paused
                              ? '继续下载 ASR'
                              : _downloading
                              ? '正在下载 ASR'
                              : '下载 ASR',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed:
                            _downloading || _importing || _busy || _recording
                            ? null
                            : () {
                                Navigator.of(sheetContext).pop();
                                unawaited(_importAsr());
                              },
                        icon: const Icon(Icons.file_open_outlined),
                        label: const Text('导入本地 ASR'),
                      ),
                      if (Platform.isAndroid && _streamingModel == null) ...[
                        TextButton.icon(
                          onPressed: _speechResourcesBusy
                              ? null
                              : () {
                                  Navigator.of(sheetContext).pop();
                                  unawaited(_openStreamingResources());
                                },
                          icon: const Icon(Icons.download_outlined),
                          label: const Text('获取流式模型'),
                        ),
                        TextButton.icon(
                          onPressed: _speechResourcesBusy
                              ? null
                              : () {
                                  Navigator.of(sheetContext).pop();
                                  unawaited(_importStreamingArchive());
                                },
                          icon: const Icon(Icons.file_open_outlined),
                          label: const Text('导入流式归档'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final languages = {'auto': '自动识别', ...widget.languages};
    final streaming = _mode == _SpeechMode.streaming;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final activeRecording =
        _recording ||
        _continuousActive ||
        (streaming && _streamingSubscription != null);
    final languageLabel =
        '${languageName(widget.source, languages[widget.source] ?? widget.source)}'
        ' → '
        '${languageName(widget.target, languages[widget.target] ?? widget.target)}';

    return LingoraBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.incognito ? '语音翻译 · 无痕' : '语音翻译'),
              Text(
                languageLabel,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: UiText.translateCurrent('音频与语音资源'),
              onPressed: _openAudioOptionsSheet,
              icon: const Icon(Icons.tune),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<_SpeechMode>(
                        showSelectedIcon: false,
                        segments: [
                          const ButtonSegment(
                            value: _SpeechMode.single,
                            label: Text('单次翻译'),
                          ),
                          const ButtonSegment(
                            value: _SpeechMode.simultaneous,
                            label: Text('分段同传'),
                          ),
                          if (_streamingModel != null)
                            const ButtonSegment(
                              value: _SpeechMode.streaming,
                              label: Text('流式同传'),
                            ),
                        ],
                        selected: {_mode},
                        onSelectionChanged:
                            _recording ||
                                _continuousActive ||
                                _busy ||
                                _streamingSubscription != null
                            ? null
                            : (selection) =>
                                  setState(() => _mode = selection.first),
                      ),
                    ),
                  ),
                  if (!_asrInstalled && !_downloading)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Material(
                        color: colors.secondaryContainer.withValues(
                          alpha: 0.75,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.download_outlined,
                                size: 18,
                                color: colors.onSecondaryContainer,
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text('尚未安装离线语音识别模型'),
                              ),
                              TextButton(
                                onPressed: _importing || _busy || _recording
                                    ? null
                                    : _downloadAsr,
                                child: const Text('一键下载'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (_downloading || _downloadProgress > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          LinearProgressIndicator(
                            value: _downloadProgress == 0
                                ? null
                                : _downloadProgress,
                          ),
                          if (_downloading && !_paused)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _pauseAsrDownload,
                                child: const Text('暂停下载'),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      children: [
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 12, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      '原文',
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                    const Spacer(),
                                    if (!streaming &&
                                        _transcript.trim().isNotEmpty)
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: UiText.translateCurrent(
                                          '翻译识别文本',
                                        ),
                                        onPressed: _busy
                                            ? null
                                            : () => _translate(_transcript),
                                        icon: const Icon(
                                          Icons.translate,
                                          size: 20,
                                        ),
                                      ),
                                    if (_transcript.trim().isNotEmpty)
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: UiText.translateCurrent(
                                          '朗读原文',
                                        ),
                                        onPressed: () => _speak(
                                          _transcript,
                                          widget.source,
                                        ),
                                        icon: const Icon(
                                          Icons.volume_up_outlined,
                                          size: 20,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: _transcriptController,
                                  readOnly: streaming,
                                  minLines: 2,
                                  maxLines: 6,
                                  textDirection: languageDirection(
                                    widget.source,
                                  ),
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    height: 1.5,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: '点击下方按钮开始说话，识别后可手动修改',
                                    hintStyle: theme.textTheme.bodyMedium
                                        ?.copyWith(
                                          color: colors.onSurfaceVariant
                                              .withValues(alpha: 0.72),
                                          height: 1.5,
                                        ),
                                    filled: false,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    disabledBorder: InputBorder.none,
                                    errorBorder: InputBorder.none,
                                    focusedErrorBorder: InputBorder.none,
                                    isDense: true,
                                    contentPadding: const EdgeInsets.only(
                                      right: 4,
                                      top: 2,
                                      bottom: 2,
                                    ),
                                  ),
                                  onChanged: (value) =>
                                      setState(() => _transcript = value),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 12, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      '译文',
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(color: colors.primary),
                                    ),
                                    const Spacer(),
                                    if (_ttsPlaying || _ttsPaused) ...[
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: UiText.translateCurrent(
                                          _ttsPaused ? '继续朗读' : '暂停朗读',
                                        ),
                                        onPressed: _ttsPaused
                                            ? _playback.resume
                                            : _playback.pause,
                                        icon: Icon(
                                          _ttsPaused
                                              ? Icons.play_arrow
                                              : Icons.pause,
                                          size: 20,
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: UiText.translateCurrent(
                                          '停止朗读',
                                        ),
                                        onPressed: _playback.stop,
                                        icon: const Icon(Icons.stop, size: 20),
                                      ),
                                    ] else if (_translation.trim().isNotEmpty)
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: UiText.translateCurrent(
                                          '朗读译文',
                                        ),
                                        onPressed: () => _speak(
                                          _translation,
                                          widget.target,
                                        ),
                                        icon: const Icon(
                                          Icons.volume_up,
                                          size: 20,
                                        ),
                                      ),
                                    if (_translation.trim().isNotEmpty)
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: UiText.translateCurrent('复制'),
                                        onPressed: () {
                                          unawaited(
                                            Clipboard.setData(
                                              ClipboardData(text: _translation),
                                            ),
                                          );
                                          setState(() => _status = '已复制译文');
                                        },
                                        icon: const Icon(
                                          Icons.copy_outlined,
                                          size: 19,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: SelectableText(
                                    _translation.isEmpty
                                        ? '译文将在这里显示'
                                        : _translation,
                                    textDirection: languageDirection(
                                      widget.target,
                                    ),
                                    style: _translation.isEmpty
                                        ? theme.textTheme.bodyMedium?.copyWith(
                                            color: colors.onSurfaceVariant
                                                .withValues(alpha: 0.72),
                                            height: 1.5,
                                          )
                                        : theme.textTheme.bodyLarge?.copyWith(
                                            height: 1.5,
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (streaming && _streamingPartial.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Card(
                              child: ListTile(
                                dense: true,
                                title: Text(_streamingPartial),
                                subtitle: Text(
                                  _streamingQueue.isNotEmpty
                                      ? '正在识别 · 待翻译 ${_streamingQueue.length}'
                                      : '正在识别',
                                ),
                              ),
                            ),
                          ),
                        if (_mode != _SpeechMode.single &&
                            _session.captions.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          InterpretationCaptionList(
                            captions: _session.captions,
                            clearEnabled:
                                !_recording && !_busy && !_continuousActive,
                            onClear: () => setState(_session.clear),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_recording && !streaming)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: _level,
                                minHeight: 5,
                              ),
                            ),
                          ),
                        if (_status case final status?)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              status,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: FilledButton.icon(
                            style: activeRecording
                                ? FilledButton.styleFrom(
                                    backgroundColor: colors.error,
                                    foregroundColor: colors.onError,
                                  )
                                : null,
                            onPressed:
                                _stoppingStreaming ||
                                    (_busy &&
                                        !_recording &&
                                        !_continuousActive &&
                                        _streamingSubscription == null)
                                ? null
                                : _toggleRecording,
                            icon: Icon(
                              activeRecording ? Icons.stop : Icons.mic,
                            ),
                            label: Text(
                              _recording
                                  ? _mode != _SpeechMode.single
                                        ? '暂停同传 · $_duration'
                                        : '结束录音 · $_duration'
                                  : _continuousActive ||
                                        (streaming &&
                                            _streamingSubscription != null)
                                  ? '暂停同传'
                                  : _busy
                                  ? '处理中'
                                  : streaming
                                  ? '开始流式同传'
                                  : _mode == _SpeechMode.simultaneous
                                  ? '开始分段同传'
                                  : '开始说话',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String get _duration {
    final elapsed = _timer.elapsed;
    final minutes = elapsed.inMinutes.toString().padLeft(2, '0');
    final seconds = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Widget _resourceTile({
    required IconData icon,
    required String title,
    required bool installed,
    required String detail,
  }) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(detail),
    trailing: Chip(
      label: Text(installed ? '已安装' : '未安装'),
      avatar: Icon(installed ? Icons.check : Icons.download_outlined, size: 16),
    ),
  );
}
