import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Text, Tooltip;
import 'package:flutter/services.dart';

import 'package:translation_memory/translation_memory.dart';
import 'package:local_database/local_database.dart';
import 'package:localization/localization.dart';
import 'language_picker.dart';
import 'package:inference_scheduler/inference_scheduler.dart';
import 'package:model_manager/model_manager.dart';
import 'package:model_registry/model_registry.dart';
import 'package:audio_processing/audio_processing.dart';
import 'package:asr_service/asr_service.dart';
import 'package:app_core/app_core.dart';
import 'package:tts_service/tts_service.dart';
import 'package:design_system/design_system.dart';

class ConversationPage extends StatefulWidget {
  const ConversationPage({
    super.key,
    required this.recorder,
    required this.tts,
    required this.engine,
    required this.model,
    required this.modelFile,
    required this.store,
    required this.languages,
    required this.source,
    required this.target,
    required this.preferences,
    required this.incognito,
  });

  final AndroidAudioRecorder recorder;
  final SpeechService tts;
  final LocalEngine engine;
  final TranslationModel model;
  final String modelFile;
  final HistoryStore store;
  final Map<String, String> languages;
  final String source;
  final String target;
  final TranslationPreferences preferences;
  final bool incognito;

  @override
  State<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationTurn {
  const _ConversationTurn({
    required this.speaker,
    required this.source,
    required this.target,
    required this.sourceLanguage,
    required this.targetLanguage,
    required this.created,
  });

  final int speaker;
  final String source;
  final String target;
  final String sourceLanguage;
  final String targetLanguage;
  final DateTime created;
}

class _ConversationPageState extends State<ConversationPage> {
  static const _permissions = MethodChannel('app.lingora/permissions');
  final _recognizer = const AndroidSpeechRecognizer();
  final _audioEnhancement = const AudioEnhancementService();
  var _audioConfig = const AudioPreprocessingConfig();
  var _audioRoute = const AudioRouteState.fallback();
  File? _gtcrnModelFile;
  File? _punctuationModelFile;
  final _turns = <_ConversationTurn>[];
  late String _firstLanguage;
  late String _secondLanguage;
  late final Stopwatch _timer = Stopwatch();
  Timer? _ticker;
  SpeechResources? _resources;
  StreamSubscription<String>? _translationSubscription;
  late final TtsPlaybackController _playback;
  TtsPreferences? _ttsPreferences;
  bool _ttsPlaying = false;
  bool _ttsPaused = false;
  bool _asrInstalled = false;
  bool _vadInstalled = false;
  bool _recording = false;
  bool _busy = false;
  bool _faceToFace = false;
  bool _autoSpeaker = true;
  int? _recordingSpeaker;
  double _level = 0;
  String? _status;

  @override
  void initState() {
    super.initState();
    _firstLanguage = _validLanguage(widget.source, widget.target);
    _secondLanguage = _validLanguage(widget.target, _firstLanguage);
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
    unawaited(_loadResources());
    unawaited(_loadTtsPreferences());
  }

  Future<void> _loadTtsPreferences() async {
    try {
      final preferences = await widget.store.ttsPreferences();
      if (mounted) setState(() => _ttsPreferences = preferences);
    } catch (error) {
      if (mounted) setState(() => _status = '无法读取语音设置 · $error');
    }
  }

  String _validLanguage(String preferred, String fallback) {
    if (preferred != 'auto' && widget.languages.containsKey(preferred)) {
      return preferred;
    }
    if (widget.languages.containsKey(fallback)) return fallback;
    if (widget.languages.containsKey('en')) return 'en';
    return widget.languages.keys.first;
  }

  String _sideLanguage(int side) =>
      side == 0 ? _firstLanguage : _secondLanguage;

  String _otherLanguage(int side) =>
      side == 0 ? _secondLanguage : _firstLanguage;

  Future<void> _loadResources() async {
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
      final asr = resources.byType(SpeechResourceType.asr);
      final vad = resources.byType(SpeechResourceType.vad);
      final installed = asr != null && await SpeechResources.isInstalled(asr);
      final vadInstalled =
          vad != null && await SpeechResources.isInstalled(vad);
      if (mounted) {
        setState(() {
          _resources = resources;
          _audioRoute = route;
          _gtcrnModelFile = gtcrnFile;
          _punctuationModelFile = punctFile;
          _asrInstalled = Platform.isIOS || installed;
          _vadInstalled = Platform.isAndroid && vadInstalled;
        });
      }
      if (Platform.isAndroid && installed) {
        unawaited(_warmupAsr(asr));
      }
    } catch (error) {
      if (mounted) setState(() => _status = '无法读取语音资源 · $error');
    }
  }

  Future<void> _warmupAsr(SpeechResource asr) async {
    try {
      final model = await SpeechResources.senseVoiceModel(asr);
      final tokens = await SpeechResources.senseVoiceTokens(asr);
      await _recognizer.warmup(
        modelPath: model.path,
        tokensPath: tokens.path,
        language: 'auto',
      );
    } catch (_) {
      // Best-effort background warmup.
    }
  }

  Future<void> _chooseLanguage(int side) async {
    final selected = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => LanguagePicker(
          title: side == 0 ? '选择我方语言' : '选择对方语言',
          languages: widget.languages,
          selected: _sideLanguage(side),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (side == 0) {
        _firstLanguage = selected;
      } else {
        _secondLanguage = selected;
      }
    });
  }

  Future<void> _toggleRecording([int? side]) async {
    if (_busy) return;
    if (_recording) {
      await _finishRecording();
      return;
    }
    if (!_asrInstalled) {
      setState(() => _status = '请先安装 SenseVoice 语音识别模型。');
      return;
    }
    try {
      final granted =
          await _permissions.invokeMethod<bool>('requestMicrophone') ?? false;
      if (!granted) {
        setState(() => _status = '麦克风权限被拒绝。');
        return;
      }
      final vad = _resources?.byType(SpeechResourceType.vad);
      String? vadPath;
      if (_vadInstalled && vad != null) {
        vadPath = (await SpeechResources.installedFile(vad)).path;
      }
      await widget.recorder.start(vadModelPath: vadPath);
      _timer
        ..reset()
        ..start();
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
      if (!mounted) return;
      setState(() {
        _recording = true;
        _recordingSpeaker = side;
        _status = side == null ? '正在聆听，请说话…' : '正在录${side == 0 ? '我方' : '对方'}…';
        _level = 0;
      });
    } catch (error) {
      if (mounted) setState(() => _status = '无法开始录音 · $error');
    }
  }

  Future<void> _finishRecording() async {
    final requestedSide = _recordingSpeaker;
    _ticker?.cancel();
    _timer.stop();
    setState(() {
      _recording = false;
      _busy = true;
      _level = 0;
      _status = '正在识别语音…';
    });
    try {
      final audio = await widget.recorder.stop();
      if (!audio.speechDetected) {
        throw StateError('未检测到有效语音，请靠近麦克风重试。');
      }
      final resources = _resources;
      final asr = resources?.byType(SpeechResourceType.asr);
      if (asr == null) throw StateError('ASR 资源清单不可用。');
      final model = await SpeechResources.senseVoiceModel(asr);
      final tokens = await SpeechResources.senseVoiceTokens(asr);
      final recognitionLanguage = requestedSide == null
          ? 'auto'
          : _sideLanguage(requestedSide);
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
        language: recognitionLanguage,
      );
      var finalText = transcript.text;
      if (_audioConfig.punctuationEnabled && _punctuationModelFile != null) {
        if (mounted) setState(() => _status = '正在恢复标点…');
        finalText = await _audioEnhancement.restorePunctuation(
          text: finalText,
          modelFile: _punctuationModelFile,
        );
      }
      var side = requestedSide;
      var detectedLanguage = recognitionLanguage;
      if (side == null) {
        final detection = detectSpeakerLanguage(finalText, {
          _firstLanguage,
          _secondLanguage,
        });
        if (_firstLanguage == _secondLanguage ||
            detection.language == null ||
            detection.confidence < 0.6) {
          side = await _askSpeaker(finalText, detection);
          if (side == null) {
            if (mounted) {
              setState(() {
                _busy = false;
                _status = '已取消未确认说话方的录音。';
              });
            }
            return;
          }
        } else {
          side = detection.language == _firstLanguage ? 0 : 1;
        }
        detectedLanguage = _sideLanguage(side);
      }
      await _translateTurn(
        side: side,
        source: finalText,
        sourceLanguage: detectedLanguage,
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '对话识别失败 · $error';
        });
      }
    }
  }

  Future<int?> _askSpeaker(
    String text,
    SpeakerLanguageDetection detection,
  ) async {
    if (!mounted) return null;
    return showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('请选择说话方'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(text),
            const SizedBox(height: 12),
            Text(
              '${detection.reason}（置信度 ${(detection.confidence * 100).round()}%）',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 0),
            child: Text('我方 · ${languageName(_firstLanguage, _firstLanguage)}'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 1),
            child: Text(
              '对方 · ${languageName(_secondLanguage, _secondLanguage)}',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _translateTurn({
    required int side,
    required String source,
    required String sourceLanguage,
  }) async {
    await _translationSubscription?.cancel();
    final targetLanguage = _otherLanguage(side);
    final terms = await widget.store.safeGlossaryTerms(
      source: sourceLanguage,
      target: targetLanguage,
    );
    final matchedGlossary = matchingGlossary(source, terms);
    final rawMemories = [
      for (final turn in _turns.reversed.take(4))
        (source: turn.source, target: turn.target),
    ];
    final memories = [
      for (final entry in filterConflictingMemories(
        rawMemories,
        matchedGlossary,
      ))
        '`${entry.source}` translates to `${entry.target}`',
    ];
    final buffer = StringBuffer();
    final complete = Completer<void>();
    _translationSubscription = widget.engine
        .translatePlan(widget.modelFile, (
          segments: [
            (
              before: '',
              text: widget.model.prompt(
                targetLanguage,
                source,
                source: sourceLanguage,
                glossary: matchedGlossary,
                memories: memories,
                preferences: widget.preferences,
              ),
            ),
          ],
          after: '',
        ))
        .decodeText()
        .listen(
          (chunk) {
            buffer.write(chunk);
            if (mounted) {
              setState(() => _status = '正在翻译 · ${buffer.toString()}');
            }
          },
          onError: (Object error) {
            if (!complete.isCompleted) complete.completeError(error);
          },
          onDone: () {
            if (!complete.isCompleted) complete.complete();
          },
        );
    try {
      await complete.future;
      final target = buffer.toString().trim();
      if (target.isEmpty) throw StateError('翻译结果为空。');
      final turn = _ConversationTurn(
        speaker: side,
        source: source,
        target: target,
        sourceLanguage: sourceLanguage,
        targetLanguage: targetLanguage,
        created: DateTime.now(),
      );
      await widget.store.record(
        source: source,
        target: target,
        sourceLanguage: sourceLanguage,
        targetLanguage: targetLanguage,
        incognito: widget.incognito,
        type: 'conversation',
      );
      if (!mounted) return;
      setState(() {
        _turns.add(turn);
        _busy = false;
        _status = null;
      });
      if (_ttsPreferences?.autoSpeak ?? true) {
        unawaited(_speak(target, targetLanguage));
      }
    } finally {
      _translationSubscription = null;
    }
  }

  Future<void> _speak(String text, String language) async {
    final preferences = _ttsPreferences;
    await _playback.play(
      text,
      language,
      rate: preferences?.rate ?? 1,
      volume: preferences?.volume ?? 1,
      voice: preferences?.voice,
    );
  }

  Future<void> _export() async {
    if (_turns.isEmpty) return;
    final text = _turns
        .map(
          (turn) =>
              '${turn.speaker == 0 ? 'A' : 'B'} '
              '${languageName(turn.sourceLanguage, turn.sourceLanguage)}: '
              '${turn.source}\n'
              '${languageName(turn.targetLanguage, turn.targetLanguage)}: '
              '${turn.target}',
        )
        .join('\n\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) setState(() => _status = '对话文本已复制，可粘贴到其他应用。');
  }

  @override
  void dispose() {
    _ticker?.cancel();
    unawaited(_translationSubscription?.cancel());
    if (_recording) unawaited(widget.recorder.stop());
    unawaited(_playback.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LingoraBackdrop(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
      title: Text(widget.incognito ? '面对面对话 · 无痕' : '面对面对话'),
      actions: [
        IconButton(
          tooltip: _faceToFace
              ? UiText.translateCurrent('退出旋转分屏')
              : UiText.translateCurrent('旋转面对面分屏'),
          isSelected: _faceToFace,
          onPressed: () => setState(() => _faceToFace = !_faceToFace),
          icon: const Icon(Icons.screen_rotation_outlined),
        ),
        IconButton(
          tooltip: UiText.translateCurrent('复制对话'),
          onPressed: _turns.isEmpty ? null : _export,
          icon: const Icon(Icons.copy_all_outlined),
        ),
        if (_ttsPlaying || _ttsPaused)
          IconButton(
            tooltip: _ttsPaused
                ? UiText.translateCurrent('继续朗读')
                : UiText.translateCurrent('暂停朗读'),
            onPressed: _ttsPaused ? _playback.resume : _playback.pause,
            icon: Icon(_ttsPaused ? Icons.play_arrow : Icons.pause),
          ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    Expanded(child: _languageButton(0, alignEnd: false)),
                    IconButton(
                      tooltip: UiText.translateCurrent('交换双方语言'),
                      onPressed: _recording || _busy
                          ? null
                          : () => setState(() {
                              final value = _firstLanguage;
                              _firstLanguage = _secondLanguage;
                              _secondLanguage = value;
                            }),
                      icon: const Icon(Icons.swap_horiz),
                    ),
                    Expanded(child: _languageButton(1, alignEnd: true)),
                  ],
                ),
              ),
              SwitchListTile(
                title: const Text('自动识别说话方'),
                subtitle: const Text('置信度不足或不支持区分时，将由你选择'),
                value: _autoSpeaker,
                onChanged: _recording || _busy
                    ? null
                    : (value) => setState(() => _autoSpeaker = value),
              ),
              if (Platform.isAndroid)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      FilterChip(
                        label: const Text('AEC 回声消除'),
                        selected: _audioConfig.aecEnabled,
                        onSelected: _recording || _busy
                            ? null
                            : (value) async {
                                final next = _audioConfig.copyWith(
                                  aecEnabled: value,
                                );
                                setState(() => _audioConfig = next);
                                final route = await _audioEnhancement.configure(
                                  aecEnabled: next.aecEnabled,
                                  preferBluetooth: next.preferBluetoothHeadset,
                                );
                                if (mounted) {
                                  setState(() => _audioRoute = route);
                                }
                              },
                      ),
                      FilterChip(
                        label: Text(
                          _audioRoute.bluetoothConnected
                              ? '蓝牙：${_audioRoute.bluetoothDeviceName.isNotEmpty ? _audioRoute.bluetoothDeviceName : '已连接'}'
                              : '蓝牙耳机路由',
                        ),
                        selected: _audioConfig.preferBluetoothHeadset,
                        onSelected: _recording || _busy
                            ? null
                            : (value) async {
                                final next = _audioConfig.copyWith(
                                  preferBluetoothHeadset: value,
                                );
                                setState(() => _audioConfig = next);
                                final route = await _audioEnhancement.configure(
                                  aecEnabled: next.aecEnabled,
                                  preferBluetooth: next.preferBluetoothHeadset,
                                );
                                if (mounted) {
                                  setState(() => _audioRoute = route);
                                }
                              },
                      ),
                      if (_gtcrnModelFile != null)
                        FilterChip(
                          label: const Text('GTCRN 降噪'),
                          selected: _audioConfig.gtcrnDenoiseEnabled,
                          onSelected: _recording || _busy
                              ? null
                              : (value) => setState(
                                    () => _audioConfig = _audioConfig.copyWith(
                                      gtcrnDenoiseEnabled: value,
                                    ),
                                  ),
                        ),
                      if (_punctuationModelFile != null)
                        FilterChip(
                          label: const Text('标点恢复'),
                          selected: _audioConfig.punctuationEnabled,
                          onSelected: _recording || _busy
                              ? null
                              : (value) => setState(
                                    () => _audioConfig = _audioConfig.copyWith(
                                      punctuationEnabled: value,
                                    ),
                                  ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: _turns.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Text('点击麦克风开始双向对话。录音、识别与翻译均在设备上运行。'),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        itemCount: _turns.length,
                        itemBuilder: (context, index) =>
                            _turnBubble(_turns[index]),
                      ),
              ),
              if (_recording)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: LinearProgressIndicator(value: _level),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                child: _autoSpeaker
                    ? FilledButton.icon(
                        onPressed: _busy ? null : _toggleRecording,
                        icon: Icon(_recording ? Icons.stop : Icons.mic),
                        label: Text(
                          _recording
                              ? '结束并识别 · ${_duration}'
                              : _busy
                              ? '处理中'
                              : '自动听音',
                        ),
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () => _toggleRecording(0),
                              icon: Icon(
                                _recording && _recordingSpeaker == 0
                                    ? Icons.stop
                                    : Icons.mic,
                              ),
                              label: const Text('我方说话'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: _busy
                                  ? null
                                  : () => _toggleRecording(1),
                              icon: Icon(
                                _recording && _recordingSpeaker == 1
                                    ? Icons.stop
                                    : Icons.mic,
                              ),
                              label: const Text('对方说话'),
                            ),
                          ),
                        ],
                      ),
              ),
              if (_status case final status?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Text(status),
                ),
            ],
          ),
        ),
      ),
    ),
    ),
  );

  Widget _languageButton(int side, {required bool alignEnd}) => OutlinedButton(
    onPressed: _recording || _busy ? null : () => _chooseLanguage(side),
    child: Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          side == 0 ? '我方' : '对方',
          style: Theme.of(context).textTheme.labelSmall,
        ),
        Text(
          languageName(_sideLanguage(side), _sideLanguage(side)),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    ),
  );

  Widget _turnBubble(_ConversationTurn turn) {
    final mine = turn.speaker == 0;
    final content = Card(
      color: mine
          ? Theme.of(context).colorScheme.secondaryContainer
          : Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: mine
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.end,
          children: [
            Text(
              '${mine ? '我方' : '对方'} · '
              '${TimeOfDay.fromDateTime(turn.created).format(context)}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
            const SizedBox(height: 6),
            Text(
              turn.source,
              textDirection: languageDirection(turn.sourceLanguage),
            ),
            const SizedBox(height: 8),
            SelectableText(
              turn.target,
              textDirection: languageDirection(turn.targetLanguage),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
      ),
    );
    final positioned = Align(
      alignment: mine
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: content,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: _faceToFace
          ? RotatedBox(quarterTurns: mine ? 0 : 2, child: positioned)
          : positioned,
    );
  }

  String get _duration {
    final elapsed = _timer.elapsed;
    return '${elapsed.inMinutes.toString().padLeft(2, '0')}:'
        '${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';
  }
}
