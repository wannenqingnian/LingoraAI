import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide InputDecoration, Text, Tooltip;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

import 'app_providers.dart';
import 'app_router.dart';

import 'package:design_system/design_system.dart';
import 'package:translation_service/translation_service.dart';
import 'conversation_page.dart';
import 'package:platform_interface/platform_interface.dart';
import 'package:translation_memory/translation_memory.dart';
import 'glossary_page.dart';
import 'history_page.dart';
import 'package:local_database/local_database.dart';
import 'package:localization/localization.dart';
import 'language_picker.dart';
import 'package:inference_scheduler/inference_scheduler.dart';
import 'package:model_manager/model_manager.dart';
import 'model_center.dart';
import 'package:model_registry/model_registry.dart';
import 'package:app_core/app_core.dart';
import 'ocr_page.dart';
import 'settings_page.dart';
import 'speech_page.dart';
import 'package:asr_service/asr_service.dart';
import 'translation_style_page.dart';
import 'package:tts_service/tts_service.dart';

void main() => runApp(const LingoraApp());

class LingoraApp extends StatelessWidget {
  const LingoraApp({super.key, this.initialTheme});

  final AppThemeSettings? initialTheme;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        if (initialTheme != null)
          themeSettingsProvider.overrideWith(
            (_) => ThemeSettingsNotifier(initialTheme!),
          ),
      ],
      child: const _LingoraAppView(),
    );
  }
}

class _LingoraAppView extends ConsumerStatefulWidget {
  const _LingoraAppView();

  @override
  ConsumerState<_LingoraAppView> createState() => _LingoraAppViewState();
}

class _LingoraAppViewState extends ConsumerState<_LingoraAppView> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = createLingoraRouter(
      homeBuilder: (_) => Consumer(
        builder: (context, ref, _) {
          final themeSettings = ref.watch(themeSettingsProvider);
          return TranslatorPage(
            onInterfaceLanguageChanged: (tag) =>
                ref.read(interfaceLanguageProvider.notifier).setTag(tag),
            themeSettings: themeSettings,
            onThemeSettingsChanged: (settings) =>
                ref.read(themeSettingsProvider.notifier).update(settings),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(interfaceLocaleProvider);
    final themeSettings = ref.watch(themeSettingsProvider);
    return MaterialApp.router(
      title: 'Lingora AI',
      debugShowCheckedModeBanner: false,
      routerConfig: _router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: (context, child) {
        UiText.activateLocale(
          Localizations.maybeLocaleOf(context) ?? const Locale('zh'),
        );
        return UiText.enableLocalization(child!);
      },
      localeListResolutionCallback: (preferred, _) =>
          resolveSystemInterfaceLocale(preferred),
      themeMode: themeSettings.mode,
      theme: LingoraTheme.build(
        style: themeSettings.style,
        accent: themeSettings.accent,
        brightness: Brightness.light,
        glassBlurEnabled: themeSettings.glassBlurEnabled,
      ),
      darkTheme: LingoraTheme.build(
        style: themeSettings.style,
        accent: themeSettings.accent,
        brightness: Brightness.dark,
        glassBlurEnabled: themeSettings.glassBlurEnabled,
      ),
    );
  }
}

class TranslatorPage extends StatefulWidget {
  const TranslatorPage({
    super.key,
    required this.onInterfaceLanguageChanged,
    this.themeSettings = defaultAppThemeSettings,
    this.onThemeSettingsChanged,
  });

  final ValueChanged<String> onInterfaceLanguageChanged;
  final AppThemeSettings themeSettings;
  final ValueChanged<AppThemeSettings>? onThemeSettingsChanged;

  @override
  State<TranslatorPage> createState() => _TranslatorPageState();
}

class _TranslatorPageState extends State<TranslatorPage>
    with WidgetsBindingObserver {
  static const _storage = MethodChannel('app.lingora/model_storage');
  static const _firstTranslationDebounce = Duration(milliseconds: 350);
  static const _translationDebounce = Duration(milliseconds: 650);
  final _input = TextEditingController();
  final _engine = const LocalEngine();
  final _languageDetector = const CompositeLanguageDetector();
  final _speech = const AndroidSpeechService();
  late final TtsPlaybackController _playback;
  final _recorder = const AndroidAudioRecorder();
  TranslationModel? _model;
  File? _modelFile;
  String? _prefetchedModelPath;
  String? _prefetchedPromptKey;
  DeviceResourceSnapshot? _deviceResources;
  StreamSubscription<String>? _translation;
  Completer<void>? _translationCancellation;
  Timer? _automaticTranslationTimer;
  TextEditingValue _lastInput = TextEditingValue.empty;
  bool? _automaticTranslation;
  var _crossSegmentContext = true;
  var _hasStartedTranslation = false;
  String _result = '';
  String? _message;
  var _source = defaultTranslationLanguages.source;
  var _target = defaultTranslationLanguages.target;
  var _languageSelectionRevision = 0;
  var _resultLanguage = 'zh';
  var _installed = false;
  var _downloadedModelRevision =
      ModelDownloadQueue.shared.translationModelRevision;
  var _busy = false;
  var _importing = false;
  var _incognito = false;
  var _openingHistory = false;
  var _openingGlossary = false;
  var _openingModelCenter = false;
  var _translationRequest = 0;
  var _choosingLanguage = false;
  var _favoriting = false;
  var _favorite = false;
  Future<HistoryStore>? _history;
  Future<int?>? _historySave;
  int? _historyId;
  var _preferences = const TranslationPreferences();
  var _translationModeSettings = const (
    mode: TranslationMode.local,
    endpoint: '',
    provider: '',
    model: '',
  );
  var _cloudApiKey = '';
  var _cloudApiKeyEndpoint = '';
  var _openingStyle = false;
  var _showSlowNotice = false;
  var _recordingSpeech = false;
  var _openingConversation = false;
  var _openingOcr = false;
  var _openingSettings = false;
  TtsPreferences? _ttsPreferences;
  var _ttsPlaying = false;
  var _ttsPaused = false;

  bool get _cloudAvailable =>
      _translationModeSettings.endpoint.trim().isNotEmpty &&
      !NetworkPolicy.strictOffline;

  bool get _canTranslate =>
      !_importing &&
      switch (_translationModeSettings.mode) {
        TranslationMode.local => _installed,
        TranslationMode.cloud => _cloudAvailable,
        TranslationMode.hybrid => _installed || _cloudAvailable,
      };

  Future<HistoryStore> _openHistory() async {
    final pending = _history ??= HistoryStore.open();
    try {
      return await pending;
    } catch (_) {
      if (identical(_history, pending)) _history = null;
      rethrow;
    }
  }

  Future<void> _chooseLanguage({
    required bool source,
    required Map<String, String> languages,
  }) async {
    if (_choosingLanguage || _busy) return;
    setState(() => _choosingLanguage = true);
    HistoryStore? store;
    var preferences = (pinned: <String>{}, recent: <String>[]);
    try {
      try {
        store = await _openHistory();
        preferences = await store.languagePreferences();
      } catch (_) {
        // Language selection still works when local preferences are unavailable.
      }
      if (!mounted) return;
      final strings = AppLocalizations.of(context)!;
      final selected = GoRouter.maybeOf(context) != null
          ? await context.push<String>(
              LingoraRoutes.languagePicker,
              extra: LanguagePickerRouteArgs(
                title: source
                    ? strings.chooseSourceLanguage
                    : strings.chooseTargetLanguage,
                languages: languages,
                selected: source ? _source : _target,
                pinned: preferences.pinned,
                recent: _incognito ? const [] : preferences.recent,
                onPin: store?.pinLanguage,
              ),
            )
          : await Navigator.of(context).push<String>(
              MaterialPageRoute(
                fullscreenDialog: true,
                builder: (_) => LanguagePicker(
                  title: source
                      ? strings.chooseSourceLanguage
                      : strings.chooseTargetLanguage,
                  languages: languages,
                  selected: source ? _source : _target,
                  pinned: preferences.pinned,
                  recent: _incognito ? const [] : preferences.recent,
                  onPin: store?.pinLanguage,
                ),
              ),
            );
      if (selected == null || !mounted) return;
      await _setTranslationLanguages(
        source ? selected : _source,
        source ? _target : selected,
      );
      if (!_incognito && selected != 'auto') {
        try {
          await store?.useLanguage(selected);
        } catch (_) {
          if (mounted) setState(() => _message = '无法更新最近使用的语种。');
        }
      }
    } finally {
      if (mounted) setState(() => _choosingLanguage = false);
    }
  }

  Future<void> _setTranslationLanguages(String source, String target) async {
    _languageSelectionRevision++;
    setState(() {
      _source = source;
      _target = target;
    });
    _prefetchLocalModel();
    _scheduleAutomaticTranslation();
    if (_incognito) return;
    try {
      final store = await _openHistory();
      await store.setTranslationLanguages(source, target);
    } catch (_) {
      if (mounted) setState(() => _message = '无法保存翻译语种。');
    }
  }

  Future<void> _showHistory() async {
    setState(() => _openingHistory = true);
    try {
      final store = await _openHistory();
      if (!mounted) return;
      final historyArgs = HistoryRouteArgs(
        store: store,
        languages: {'auto': '自动识别', ...?_model?.languages},
      );
      if (GoRouter.maybeOf(context) != null) {
        await context.push<void>(LingoraRoutes.history, extra: historyArgs);
      } else {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => HistoryPage(
              store: historyArgs.store,
              languages: historyArgs.languages,
            ),
          ),
        );
      }
      if (mounted) await _loadPreferences();
      final id = _historyId;
      if (id != null) {
        final favorite = await store.isFavorite(id);
        if (mounted && _historyId == id) {
          setState(() {
            if (favorite == null) _historyId = null;
            _favorite = favorite ?? false;
          });
        }
      }
    } catch (_) {
      if (mounted) setState(() => _message = '无法打开本地翻译历史。');
    } finally {
      if (mounted) setState(() => _openingHistory = false);
    }
  }

  Future<void> _showSpeech() async {
    final model = _model;
    if (model == null || _busy || _recordingSpeech) return;
    setState(() => _recordingSpeech = true);
    try {
      final modelFile = await model.file;
      final store = await _openHistory();
      if (!mounted) return;
      final speechArgs = SpeechRouteArgs(
        recorder: _recorder,
        tts: _speech,
        engine: _engine,
        model: model,
        modelFile: modelFile,
        languages: model.languages,
        source: _source,
        target: _target,
        preferences: _preferences,
        incognito: _incognito,
        store: store,
      );
      if (GoRouter.maybeOf(context) != null) {
        await context.push<void>(LingoraRoutes.speech, extra: speechArgs);
      } else {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => SpeechPage(
              recorder: speechArgs.recorder,
              tts: speechArgs.tts,
              engine: speechArgs.engine,
              model: speechArgs.model,
              modelFile: speechArgs.modelFile,
              languages: speechArgs.languages,
              source: speechArgs.source,
              target: speechArgs.target,
              preferences: speechArgs.preferences,
              incognito: speechArgs.incognito,
              store: speechArgs.store,
            ),
          ),
        );
      }
      if (mounted) await _loadPreferences();
    } catch (error) {
      if (mounted) setState(() => _message = '无法打开语音翻译 · $error');
    } finally {
      if (mounted) setState(() => _recordingSpeech = false);
    }
  }

  Future<void> _showOcr() async {
    final model = _model;
    if (model == null || _busy || _openingOcr) return;
    setState(() => _openingOcr = true);
    try {
      final store = await _openHistory();
      final modelFile = await model.file;
      if (!mounted) return;
      final ocrArgs = OcrRouteArgs(
        engine: _engine,
        translationModel: model,
        translationModelFile: modelFile,
        store: store,
        languages: model.languages,
        source: _source,
        target: _target,
        preferences: _preferences,
        incognito: _incognito,
      );
      if (GoRouter.maybeOf(context) != null) {
        await context.push<void>(LingoraRoutes.ocr, extra: ocrArgs);
      } else {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => OcrPage(
              engine: ocrArgs.engine,
              translationModel: ocrArgs.translationModel,
              translationModelFile: ocrArgs.translationModelFile,
              store: ocrArgs.store,
              languages: ocrArgs.languages,
              source: ocrArgs.source,
              target: ocrArgs.target,
              preferences: ocrArgs.preferences,
              incognito: ocrArgs.incognito,
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _message = '无法打开拍照翻译 · $error');
    } finally {
      if (mounted) setState(() => _openingOcr = false);
    }
  }

  Future<void> _showConversation() async {
    final model = _model;
    if (model == null || _busy || _openingConversation) return;
    setState(() => _openingConversation = true);
    try {
      final modelFile = await model.file;
      final store = await _openHistory();
      if (!mounted) return;
      final conversationArgs = ConversationRouteArgs(
        recorder: _recorder,
        tts: _speech,
        engine: _engine,
        model: model,
        modelFile: modelFile.path,
        store: store,
        languages: model.languages,
        source: _source,
        target: _target,
        preferences: _preferences,
        incognito: _incognito,
      );
      if (GoRouter.maybeOf(context) != null) {
        await context.push<void>(
          LingoraRoutes.conversation,
          extra: conversationArgs,
        );
      } else {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ConversationPage(
              recorder: conversationArgs.recorder,
              tts: conversationArgs.tts,
              engine: conversationArgs.engine,
              model: conversationArgs.model,
              modelFile: conversationArgs.modelFile,
              store: conversationArgs.store,
              languages: conversationArgs.languages,
              source: conversationArgs.source,
              target: conversationArgs.target,
              preferences: conversationArgs.preferences,
              incognito: conversationArgs.incognito,
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _message = '无法打开面对面对话 · $error');
    } finally {
      if (mounted) setState(() => _openingConversation = false);
    }
  }

  Future<void> _showSettings() async {
    if (_openingSettings) return;
    setState(() => _openingSettings = true);
    try {
      final store = await _openHistory();
      if (!mounted) return;
      final settingsArgs = SettingsRouteArgs(
        store: store,
        modelName: _model?.name ?? '未配置本地模型',
        modelInstalled: _installed,
        initialApiKey:
            _cloudApiKeyEndpoint == _translationModeSettings.endpoint
            ? _cloudApiKey
            : '',
        onSessionApiKeyChanged: (endpoint, key) {
          if (mounted) {
            setState(() {
              _cloudApiKeyEndpoint = endpoint;
              _cloudApiKey = key;
            });
          }
        },
        onOpenModelCenter: _showModelCenter,
        onOpenGlossary: _showGlossary,
        onOpenStyle: _showTranslationStyle,
        onInterfaceLanguageChanged: widget.onInterfaceLanguageChanged,
        onAutomaticTranslationChanged: _setAutomaticTranslation,
        themeSettings: widget.themeSettings,
        onThemeSettingsChanged: _applyThemeSettings,
      );
      if (GoRouter.maybeOf(context) != null) {
        await context.push<void>(LingoraRoutes.settings, extra: settingsArgs);
      } else {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => SettingsPage(
              store: settingsArgs.store,
              modelName: settingsArgs.modelName,
              modelInstalled: settingsArgs.modelInstalled,
              initialApiKey: settingsArgs.initialApiKey,
              onSessionApiKeyChanged: settingsArgs.onSessionApiKeyChanged,
              onOpenModelCenter: settingsArgs.onOpenModelCenter,
              onOpenGlossary: settingsArgs.onOpenGlossary,
              onOpenStyle: settingsArgs.onOpenStyle,
              onInterfaceLanguageChanged:
                  settingsArgs.onInterfaceLanguageChanged,
              onAutomaticTranslationChanged:
                  settingsArgs.onAutomaticTranslationChanged,
              themeSettings: settingsArgs.themeSettings,
              onThemeSettingsChanged: settingsArgs.onThemeSettingsChanged,
            ),
          ),
        );
      }
      if (mounted) {
        await _loadModel();
        await _loadPreferences(loadLanguages: true);
      }
    } catch (error) {
      if (mounted) setState(() => _message = '无法打开设置 · $error');
    } finally {
      if (mounted) {
        setState(() => _openingSettings = false);
        if (!_busy && _result.isEmpty) _scheduleAutomaticTranslation();
      }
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

  Future<void> _share() async {
    if (_result.trim().isEmpty) return;
    final text = '${_input.text}\n\n$_result\n\nLingora AI · 本地离线翻译';
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      setState(() => _message = '原文和译文已复制，可粘贴到任意应用分享。');
    }
  }

  Future<void> _showGlossary() async {
    final model = _model;
    if (model == null || _openingGlossary || _busy) return;
    setState(() => _openingGlossary = true);
    try {
      final store = await _openHistory();
      if (!mounted) return;
      var effectiveSource = _source;
      if (effectiveSource == 'auto') {
        final sample = _input.text.trim();
        if (sample.isNotEmpty) {
          final detected = await _languageDetector.detect(sample);
          final detectedCode = detected?.language;
          if (detectedCode != null &&
              model.languages.containsKey(detectedCode)) {
            effectiveSource = detectedCode;
          }
        }
      }
      if (!mounted) return;
      final glossaryArgs = GlossaryRouteArgs(
        store: store,
        languages: model.languages,
        source: effectiveSource,
        target: _target,
      );
      if (GoRouter.maybeOf(context) != null) {
        await context.push<void>(LingoraRoutes.glossary, extra: glossaryArgs);
      } else {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => GlossaryPage(
              store: glossaryArgs.store,
              languages: glossaryArgs.languages,
              source: glossaryArgs.source,
              target: glossaryArgs.target,
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _message = '无法打开术语库。');
    } finally {
      if (mounted) setState(() => _openingGlossary = false);
    }
  }

  Future<void> _showTranslationStyle() async {
    if (_openingStyle || _busy) return;
    setState(() => _openingStyle = true);
    try {
      final store = await _openHistory();
      if (!mounted) return;
      final styleArgs = StyleRouteArgs(
        initial: _preferences,
        onSave: (preferences) async {
          await store.setTranslationPreferences(preferences);
          if (mounted) setState(() => _preferences = preferences);
        },
      );
      if (GoRouter.maybeOf(context) != null) {
        await context.push<void>(LingoraRoutes.style, extra: styleArgs);
      } else {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => TranslationStylePage(
              initial: styleArgs.initial,
              onSave: styleArgs.onSave,
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _message = '无法打开翻译风格。');
    } finally {
      if (mounted) setState(() => _openingStyle = false);
    }
  }

  Future<void> _saveHistory(
    String source,
    String target,
    String sourceLanguage,
    String targetLanguage,
  ) async {
    final storeAndSave = _openHistory().then(
      (store) => store.record(
        source: source,
        target: target,
        sourceLanguage: sourceLanguage,
        targetLanguage: targetLanguage,
        incognito: false,
      ),
    );
    _historySave = storeAndSave;
    try {
      final id = await storeAndSave;
      if (mounted && identical(_historySave, storeAndSave)) {
        setState(() => _historyId = id);
      }
    } catch (_) {
      if (mounted && identical(_historySave, storeAndSave)) {
        setState(() => _message = '译文未能保存到本机。');
      }
    }
  }

  Future<void> _toggleFavorite() async {
    final id = _historyId;
    if (id == null || _favoriting) return;
    final next = !_favorite;
    setState(() => _favoriting = true);
    try {
      await (await _openHistory()).setFavorite(id, next);
      if (mounted && _historyId == id) setState(() => _favorite = next);
    } catch (_) {
      if (mounted) setState(() => _message = '无法更新收藏。');
    } finally {
      if (mounted) setState(() => _favoriting = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (Platform.isAndroid) {
      NetworkPolicy.readWifiOnlyDownloads = () async =>
          (await _openHistory()).wifiOnlyDownloads();
    }
    _playback = TtsPlaybackController(
      _speech,
      onStateChanged: (playing, paused) {
        if (mounted) {
          setState(() {
            _ttsPlaying = playing;
            _ttsPaused = paused;
          });
        }
      },
      onError: (error) {
        if (mounted) setState(() => _message = speechPlaybackError(error));
      },
    );
    _input.addListener(_onInputChanged);
    ModelDownloadQueue.shared.addListener(_onModelDownloadChanged);
    unawaited(_loadModel());
    unawaited(_loadPreferences(loadLanguages: true));
  }

  void _onModelDownloadChanged() {
    final revision = ModelDownloadQueue.shared.translationModelRevision;
    if (_downloadedModelRevision == revision) return;
    _downloadedModelRevision = revision;
    unawaited(_loadModel());
  }

  void _onInputChanged() {
    final current = _input.value;
    final previous = _lastInput;
    _lastInput = current;
    if (previous.text == current.text &&
        previous.composing == current.composing) {
      return;
    }
    if (previous.text != current.text) {
      unawaited(_cancelTranslation());
      setState(() {
        _busy = false;
        _showSlowNotice = false;
        _result = '';
        _message = null;
        _historyId = null;
        _historySave = null;
        _favorite = false;
      });
    }
    _scheduleAutomaticTranslation();
  }

  void _setAutomaticTranslation(bool enabled) {
    if (!mounted || _automaticTranslation == enabled) return;
    _automaticTranslation = enabled;
    if (enabled) {
      if (_result.isEmpty && !_busy && !_openingSettings) {
        _scheduleAutomaticTranslation();
      }
    } else {
      _automaticTranslationTimer?.cancel();
      if (_busy) _stop();
    }
  }

  void _scheduleAutomaticTranslation() {
    _automaticTranslationTimer?.cancel();
    final input = _input.value;
    if (_automaticTranslation != true ||
        !_canTranslate ||
        input.text.trim().isEmpty) {
      return;
    }
    _prefetchLocalModel();
    if (input.isComposingRangeValid && !input.composing.isCollapsed) return;
    final debounce = _hasStartedTranslation
        ? _translationDebounce
        : _firstTranslationDebounce;
    _automaticTranslationTimer = Timer(debounce, () {
      if (mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          !_openingSettings) {
        unawaited(_translate());
      }
    });
  }

  void _prefetchLocalModel({bool force = false}) {
    final file = _modelFile;
    final model = _model;
    final resources = _deviceResources;
    if (!Platform.isAndroid ||
        _busy ||
        _openingSettings ||
        _incognito ||
        _translationModeSettings.mode == TranslationMode.cloud ||
        !_installed ||
        file == null ||
        model == null ||
        resources == null ||
        resources.mode == PerformanceMode.batterySaver ||
        InferenceRuntimeConfiguration.warmTranslationBudgetBytes <= 0 ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final promptKey =
        '${file.path}|$_source|$_target|${_preferences.encode()}';
    if (!force &&
        LocalEngine.hasWarmModel &&
        _prefetchedModelPath == file.path &&
        _prefetchedPromptKey == promptKey) {
      return;
    }
    _prefetchedModelPath = file.path;
    _prefetchedPromptKey = promptKey;
    final warmPrefix = model.promptPrefix(
      _target,
      source: _source,
      preferences: _preferences,
    );
    unawaited(
      LocalEngine.prefetchModel(
        file.path,
        model.sizeBytes,
        warmPrefix: warmPrefix,
      ),
    );
  }

  Future<void> _loadPreferences({bool loadLanguages = false}) async {
    final languageRevision = _languageSelectionRevision;
    try {
      final store = await _openHistory();
      if (loadLanguages && !_incognito) {
        final languages = await store.translationLanguages();
        if (mounted &&
            !_incognito &&
            languageRevision == _languageSelectionRevision) {
          setState(() {
            _source = languages.source;
            _target = languages.target;
          });
        }
      }
      final interfaceLanguage = await store.interfaceLanguage();
      if (mounted) widget.onInterfaceLanguageChanged(interfaceLanguage);
      final savedTheme = await store.themeSettings();
      if (mounted) widget.onThemeSettingsChanged?.call(savedTheme);
      final preferences = await store.translationPreferences();
      final maintenance = await store.maintenanceSettings();
      final ttsPreferences = await store.ttsPreferences();
      final performanceMode = await store.performanceMode();
      final experimentalGpu = await store.experimentalGpuEnabled();
      final modelUpdates = await store.modelUpdateSettings();
      final translationMode = await store.translationModeSettings();
      final automaticTranslation = await store.automaticTranslationEnabled();
      final crossSegmentContext = await store.crossSegmentContextEnabled();
      NetworkPolicy.strictOffline = maintenance.strictOffline;
      if (mounted) {
        setState(() {
          _preferences = preferences;
          _ttsPreferences = ttsPreferences;
          _crossSegmentContext = crossSegmentContext;
          if (_translationModeSettings != translationMode) {
            _automaticTranslationTimer?.cancel();
          }
          _translationModeSettings = translationMode;
        });
        _setAutomaticTranslation(automaticTranslation);
      }
      try {
        final device = await const DeviceResourceDetector().read();
        final mode = PerformanceMode.values.firstWhere(
          (candidate) => candidate.name == performanceMode,
          orElse: () => PerformanceMode.automatic,
        );
        final resources = DeviceResourceSnapshot.adapt(
          device,
          mode,
          experimentalGpu: experimentalGpu,
        );
        InferenceRuntimeConfiguration.configure(resources);
        if (mounted) {
          _deviceResources = resources;
          _prefetchLocalModel();
        }
      } on Object {
        // Defaults keep translation available when a platform channel is absent.
      }
      if (modelUpdates.automaticChecks &&
          modelUpdates.catalogUrl.isNotEmpty &&
          !maintenance.strictOffline) {
        unawaited(_checkModelCatalogUpdates(modelUpdates.catalogUrl));
      }
    } catch (_) {
      // Translation remains available with the default style.
    } finally {
      if (_automaticTranslation == null) _setAutomaticTranslation(true);
    }
  }

  Future<void> _checkModelCatalogUpdates(String source) async {
    try {
      await const ModelCatalogRepository().fetchAndStage(Uri.parse(source));
    } on Object {
      // The last signed catalog remains usable when an update check fails.
    }
  }

  Future<void> _loadModel() async {
    try {
      final model = await TranslationModel.load();
      final file = await model.file;
      final installed =
          await file.exists() && await file.length() == model.sizeBytes;
      if (mounted) {
        setState(() {
          _model = model;
          _modelFile = file;
          _installed = installed;
        });
        if (installed && _result.isEmpty && !_busy && !_openingSettings) {
          _prefetchLocalModel();
          _scheduleAutomaticTranslation();
        }
      }
    } catch (error) {
      if (mounted) setState(() => _message = '$error');
    }
  }

  Future<void> _importModel() async {
    final model = _model;
    if (model == null || _importing || _busy) return;
    setState(() {
      _importing = true;
      _message = null;
    });
    try {
      String? path;
      Stream<List<int>>? readStream;
      if (Platform.isAndroid) {
        path = await _storage.invokeMethod<String>('pickModelFile');
        if (path == null) return;
      } else {
        final selection = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['gguf'],
          withReadStream: true,
        );
        if (selection == null) return;
        final selected = selection.files.single;
        path = selected.path;
        readStream = selected.readStream;
      }
      final temporary = await getTemporaryDirectory();
      final support = await getApplicationSupportDirectory();
      final ownedStaging =
          Platform.isAndroid &&
          path != null &&
          (path.startsWith('${temporary.path}/file_picker/') ||
              path.startsWith('${support.path}/model-staging/'));
      if (ownedStaging) {
        if (mounted) setState(() => _message = '正在校验模型文件…');
        final cached = File(path);
        try {
          await model.installStagedModel(cached);
        } on FormatException {
          await cached.delete();
          rethrow;
        }
      } else {
        final stream = readStream;
        if (stream == null) {
          throw StateError('Could not read the selected file.');
        }
        var lastMegabytes = -1;
        await model.importModel(
          stream,
          progress: (bytes) {
            final megabytes = bytes ~/ (1024 * 1024);
            if (megabytes != lastMegabytes && mounted) {
              lastMegabytes = megabytes;
              setState(() => _message = '正在导入 · $megabytes MiB');
            }
          },
        );
      }
      if (mounted) {
        setState(() {
          _installed = true;
          _message = '模型已安装，SHA-256 校验通过。';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _message = '导入失败 · $error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _showModelCenter() async {
    final model = _model;
    final file = _modelFile;
    if (model == null ||
        file == null ||
        _busy ||
        _importing ||
        _openingModelCenter) {
      return;
    }
    setState(() => _openingModelCenter = true);
    try {
      final centerArgs = ModelCenterRouteArgs(
        model: model,
        installed: _installed,
        file: file,
      );
      final import = GoRouter.maybeOf(context) != null
          ? await context.push<bool>(
              LingoraRoutes.modelCenter,
              extra: centerArgs,
            )
          : await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => ModelCenter(
                  model: centerArgs.model,
                  installed: centerArgs.installed,
                  file: centerArgs.file,
                ),
              ),
            );
      if (!mounted) return;
      final installed =
          await file.exists() && await file.length() == model.sizeBytes;
      if (!mounted) return;
      setState(() => _installed = installed);
      if (import == true) await _importModel();
    } on FileSystemException {
      if (mounted) setState(() => _message = '无法读取模型文件。');
    } finally {
      if (mounted) setState(() => _openingModelCenter = false);
    }
  }

  Future<void> _translate() async {
    _automaticTranslationTimer?.cancel();
    final text = _input.text;
    final model = _model;
    final file = _modelFile;
    final settings = _translationModeSettings;
    final localAvailable = _installed && model != null && file != null;
    final cloudAvailable = _cloudAvailable;
    if (_busy || !_canTranslate || text.trim().isEmpty) {
      return;
    }
    _hasStartedTranslation = true;
    setState(() {
      _result = '';
      _resultLanguage = _target;
      _message = null;
      _busy = true;
      _historyId = null;
      _historySave = null;
      _favorite = false;
      _showSlowNotice = false;
    });
    final rawSourceLanguage = _source;
    var sourceLanguage = rawSourceLanguage;
    if (rawSourceLanguage == 'auto') {
      final detected = await _languageDetector.detect(
        text,
        supportedLanguages: model?.languages.keys.toSet(),
      );
      if (detected != null &&
          detected.confidence >= 0.72 &&
          detected.language != _target) {
        sourceLanguage = detected.language;
      }
    }
    final targetLanguage = _target;
    final incognito = _incognito;
    final request = ++_translationRequest;
    final cancellation = Completer<void>();
    _translationCancellation = cancellation;
    var failed = false;
    var usedCloudFallback = false;
    final slowTimer = Timer(const Duration(seconds: 15), () {
      if (mounted && _busy && request == _translationRequest) {
        setState(() => _showSlowNotice = true);
      }
    });
    unawaited(cancellation.future.then((_) => slowTimer.cancel()));
    String? glossaryWarning;
    try {
      model?.validateInput(text);
      final plan = splitTranslation(text);
      final count = plan.segments.length;
      if (count == 0) throw const FormatException('没有可翻译的文字。');
      List<GlossaryTerm> terms = const [];
      HistoryStore? store;
      try {
        store = await _openHistory();
        final entries = await store.glossaryEntries(
          source: sourceLanguage,
          target: targetLanguage,
        );
        terms = [for (final entry in entries) entry.term];
      } catch (_) {
        glossaryWarning = '术语库读取失败，本次使用通用翻译。';
      }
      if (!mounted || request != _translationRequest) return;
      final segmentGlossary = [
        for (final segment in plan.segments)
          matchingGlossary(segment.text, terms),
      ];
      final allMatchedGlossary = [
        for (final matched in segmentGlossary) ...matched,
      ];
      final memoryEntries = <({String source, String target})>[];
      if (store != null) {
        for (var i = 0; i < plan.segments.length; i++) {
          final segment = plan.segments[i];
          if (!mounted || request != _translationRequest) return;
          try {
            final similar = await store.similarTranslations(
              segment.text,
              sourceLanguage: sourceLanguage,
              targetLanguage: targetLanguage,
            );
            memoryEntries.addAll(
              filterConflictingMemories(
                similar
                    .map(
                      (entry) => (source: entry.source, target: entry.target),
                    )
                    .toList(),
                segmentGlossary[i],
              ),
            );
          } catch (_) {
            // Translation memory is optional when the local database is absent.
          }
        }
      }
      if (!mounted || request != _translationRequest) return;
      final filteredMemories = filterConflictingMemories(
        memoryEntries,
        allMatchedGlossary,
      );
      void showSegment(int index) {
        if (count > 1 && mounted && request == _translationRequest) {
          setState(() => _message = '正在翻译第 $index / $count 段');
        }
      }

      Stream<String> runLocal() async* {
        final localModel = model;
        final localFile = file;
        if (localModel == null || localFile == null) {
          throw StateError('本地翻译模型未安装。');
        }
        yield* translatePlanWithContext(
          engine: _engine,
          modelPath: localFile.path,
          model: localModel,
          plan: plan,
          sourceLanguage: sourceLanguage,
          targetLanguage: targetLanguage,
          segmentGlossary: segmentGlossary,
          baseMemories: filteredMemories,
          preferences: _preferences,
          enableCrossSegmentContext: _crossSegmentContext,
          allowReuse: !_incognito,
          onSegment: count > 1 ? showSegment : null,
          cancelSignal: cancellation.future,
        );
      }

      Stream<String> runCloud() async* {
        if (cancellation.isCompleted) return;
        final client = CloudTranslationClient(
          endpoint: settings.endpoint,
          apiKey: _cloudApiKeyEndpoint == settings.endpoint ? _cloudApiKey : '',
          provider: settings.provider,
          model: settings.model,
        );
        for (final (index, segment) in plan.segments.indexed) {
          showSegment(index + 1);
          final String translated;
          try {
            translated = await client.translate(
              CloudTranslationRequest(
                text: segment.text,
                sourceLanguage: sourceLanguage,
                targetLanguage: targetLanguage,
                glossary: segmentGlossary[index],
                memories: filteredMemories,
                preferences: _preferences,
              ),
              cancelSignal: cancellation.future,
            );
          } catch (_) {
            if (cancellation.isCompleted) return;
            rethrow;
          }
          if (cancellation.isCompleted) return;
          if (translated.trim().isEmpty) {
            throw const FormatException('云端翻译返回了空译文。');
          }
          yield translated;
        }
      }

      _translation = const TranslationRouter()
          .translate(
            mode: settings.mode,
            localAvailable: localAvailable,
            cloudAvailable: cloudAvailable,
            strictOffline: NetworkPolicy.strictOffline,
            local: runLocal,
            cloud: runCloud,
            onLocalFallback: (error) {
              usedCloudFallback = true;
              if (mounted && request == _translationRequest) {
                setState(() {
                  _result = '';
                  _message = '本地翻译失败，正在切换云端翻译。';
                });
              }
            },
          )
          .listen(
            (chunk) {
              if (mounted && request == _translationRequest) {
                setState(() => _result += chunk);
              }
            },
            onError: (Object error) {
              failed = true;
              slowTimer.cancel();
              if (identical(_translationCancellation, cancellation)) {
                _translationCancellation = null;
              }
              if (!cancellation.isCompleted) cancellation.complete();
              if (mounted && request == _translationRequest) {
                setState(() => _message = '翻译失败 · $error');
              }
            },
            onDone: () {
              slowTimer.cancel();
              if (identical(_translationCancellation, cancellation)) {
                _translationCancellation = null;
              }
              if (!cancellation.isCompleted) cancellation.complete();
              if (!mounted || request != _translationRequest) return;
              _translation = null;
              setState(() {
                _busy = false;
                _showSlowNotice = false;
                if (!failed) {
                  _message =
                      glossaryWarning ??
                      (usedCloudFallback ? '已使用云端翻译。' : null);
                }
              });
              if (!failed && !incognito && _result.trim().isNotEmpty) {
                unawaited(
                  _saveHistory(text, _result, sourceLanguage, targetLanguage),
                );
              }
            },
          );
    } catch (error) {
      slowTimer.cancel();
      if (identical(_translationCancellation, cancellation)) {
        _translationCancellation = null;
      }
      if (!cancellation.isCompleted) cancellation.complete();
      if (mounted && request == _translationRequest) {
        setState(() {
          _message = '翻译失败 · $error';
          _busy = false;
        });
      }
    }
  }

  Future<void>? _cancelTranslation() {
    ++_translationRequest;
    final cancellation = _translationCancellation;
    _translationCancellation = null;
    if (cancellation != null && !cancellation.isCompleted) {
      cancellation.complete();
    }
    final translation = _translation;
    _translation = null;
    return translation?.cancel();
  }

  void _stop() {
    _automaticTranslationTimer?.cancel();
    unawaited(_cancelTranslation());
    setState(() {
      _busy = false;
      _showSlowNotice = false;
      _message = '已停止翻译。';
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    final foreground = state == AppLifecycleState.resumed;
    LocalEngine.setForeground(foreground);
    if (foreground) {
      _prefetchLocalModel();
    }
  }

  @override
  void didHaveMemoryPressure() {
    _prefetchedModelPath = null;
    _prefetchedPromptKey = null;
    LocalEngine.releaseWarmModel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LocalEngine.releaseWarmModel();
    _automaticTranslationTimer?.cancel();
    unawaited(_cancelTranslation());
    unawaited(_playback.stop());
    _input.removeListener(_onInputChanged);
    ModelDownloadQueue.shared.removeListener(_onModelDownloadChanged);
    _input.dispose();
    super.dispose();
  }

  void _applyThemeSettings(AppThemeSettings next) {
    widget.onThemeSettingsChanged?.call(next);
    unawaited(
      _openHistory()
          .then((store) => store.setThemeSettings(next))
          .catchError((_) {}),
    );
  }

  Future<void> _pasteInput() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty || !mounted) return;
    _input.text = text;
    _input.selection = TextSelection.collapsed(offset: text.length);
  }

  void _clearInput() {
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final tokens = LingoraThemeTokens.of(context);
    final languages = _model?.languages ?? const <String, String>{};
    final nativePlatform = Platform.isAndroid || Platform.isIOS;
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final translationMode = _translationModeSettings.mode;
    final cloudService = CloudTranslationProvider.forEndpoint(
      _translationModeSettings.endpoint,
    );
    final cloudAvailable = _translationModeSettings.endpoint.trim().isNotEmpty;
    final canTranslate = _canTranslate;
    final statusSubtitle = switch (translationMode) {
      TranslationMode.local => _model?.name ?? strings.loadingModelConfig,
      TranslationMode.cloud =>
        cloudAvailable
            ? cloudService == CloudTranslationProvider.custom
                  ? 'HTTPS · ${Uri.parse(_translationModeSettings.endpoint).host}'
                  : cloudService.label
            : strings.cloudNotConfigured,
      TranslationMode.hybrid =>
        _installed && cloudAvailable
            ? strings.cloudFallbackLabel(_model?.name ?? strings.localModel)
            : cloudAvailable
            ? strings.cloudFallback
            : strings.cloudNotConfigured,
    };

    return LingoraBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          titleSpacing: 16,
          title: Tooltip(
            message: statusSubtitle,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.circle,
                  size: 8,
                  color: canTranslate ? Colors.green : colors.outline,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    canTranslate ? '可用' : '未就绪',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            IconButton(
              tooltip: UiText.translateCurrent('外观与主题'),
              onPressed: () => showLingoraThemeSheet(
                context,
                current: widget.themeSettings,
                onChanged: _applyThemeSettings,
              ),
              icon: Icon(
                tokens.isGlass
                    ? Icons.auto_awesome_outlined
                    : Icons.palette_outlined,
              ),
            ),
            IconButton(
              tooltip: _incognito
                  ? strings.disableIncognito
                  : strings.enableIncognito,
              isSelected: _incognito,
              onPressed: _busy
                  ? null
                  : () {
                      setState(() => _incognito = !_incognito);
                      if (_incognito) LocalEngine.releaseWarmModel();
                    },
              icon: const Icon(Icons.visibility_outlined),
              selectedIcon: Icon(Icons.visibility_off, color: colors.primary),
            ),
            IconButton(
              tooltip: strings.glossary,
              onPressed: _busy || _openingGlossary || _model == null
                  ? null
                  : _showGlossary,
              icon: const Icon(Icons.menu_book_outlined),
            ),
            IconButton(
              tooltip: strings.translationHistory,
              onPressed: _openingHistory || _favoriting ? null : _showHistory,
              icon: const Icon(Icons.history_rounded),
            ),
            IconButton(
              tooltip: strings.settings,
              onPressed: _openingSettings ? null : _showSettings,
              icon: const Icon(Icons.settings_outlined),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      children: [
                        SizedBox(
                          height: 3,
                          child: _busy || _importing
                              ? const ClipRRect(
                                  borderRadius: BorderRadius.all(
                                    Radius.circular(999),
                                  ),
                                  child: LinearProgressIndicator(minHeight: 3),
                                )
                              : null,
                        ),
                        if (languages.isNotEmpty) ...[
                          SizedBox(height: keyboardVisible ? 4 : 8),
                          LingoraSurface(
                            elevated: true,
                            radius: 999,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _language(
                                    strings.sourceText,
                                    _source,
                                    {'auto': strings.autoDetect, ...languages},
                                    source: true,
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  child: IconButton.filledTonal(
                                    tooltip: strings.swapLanguages,
                                    onPressed: _busy || _source == 'auto'
                                        ? null
                                        : () => unawaited(
                                            _setTranslationLanguages(
                                              _target,
                                              _source,
                                            ),
                                          ),
                                    icon: const Icon(
                                      Icons.swap_horiz_rounded,
                                      size: 20,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: _language(
                                    strings.targetText,
                                    _target,
                                    languages,
                                    source: false,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        LingoraSurface(
                          key: const ValueKey('source-editor'),
                          elevated: true,
                          padding: const EdgeInsets.fromLTRB(14, 2, 12, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      strings.sourceText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.labelMedium?.copyWith(
                                        color: colors.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (nativePlatform)
                                    IconButton(
                                      tooltip: strings.speakSource,
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _input.text.isEmpty
                                          ? null
                                          : () => _speak(_input.text, _source),
                                      icon: const Icon(
                                        Icons.volume_up_outlined,
                                        size: 18,
                                      ),
                                    ),
                                  if (_input.text.isNotEmpty) ...[
                                    Text(
                                      '${_input.text.length}',
                                      style: textTheme.labelSmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  IconButton(
                                    tooltip: strings.translationStyle,
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _busy || _openingStyle
                                        ? null
                                        : _showTranslationStyle,
                                    icon: Icon(
                                      Icons.tune_rounded,
                                      size: 18,
                                      color: _preferences.isDefault
                                          ? null
                                          : colors.primary,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: UiText.translateCurrent('粘贴'),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _pasteInput,
                                    icon: const Icon(
                                      Icons.content_paste_rounded,
                                      size: 18,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: UiText.translateCurrent('清空'),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _input.text.isEmpty
                                        ? null
                                        : _clearInput,
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                    ),
                                  ),
                                ],
                              ),
                              TextField(
                                controller: _input,
                                textDirection: _source == 'auto'
                                    ? null
                                    : languageDirection(_source) ??
                                          TextDirection.ltr,
                                minLines: keyboardVisible ? 1 : 3,
                                maxLines: keyboardVisible ? 2 : 7,
                                style: textTheme.bodyLarge?.copyWith(
                                  height: 1.5,
                                ),
                                decoration: InputDecoration(
                                  hintText: strings.sourceInputHint,
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        LingoraSurface(
                          tintColor: _result.isNotEmpty && !tokens.isGlass
                              ? colors.primaryContainer.withValues(alpha: 0.32)
                              : null,
                          padding: const EdgeInsets.fromLTRB(14, 2, 12, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colors.primary.withValues(
                                            alpha: 0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: Text(
                                          strings.targetText,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.labelMedium
                                              ?.copyWith(
                                                color: colors.primary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (_busy)
                                    IconButton(
                                      tooltip: strings.stop,
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _stop,
                                      icon: const Icon(
                                        Icons.stop_rounded,
                                        size: 18,
                                      ),
                                    ),
                                  if (_historyId != null && !_incognito)
                                    IconButton(
                                      tooltip: _favorite
                                          ? strings.removeFavorite
                                          : strings.addFavorite,
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _favoriting || _openingHistory
                                          ? null
                                          : _toggleFavorite,
                                      icon: Icon(
                                        _favorite
                                            ? Icons.star_rounded
                                            : Icons.star_outline_rounded,
                                        color: _favorite
                                            ? colors.primary
                                            : null,
                                      ),
                                    ),
                                  IconButton(
                                    tooltip: strings.copyTranslation,
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _result.isEmpty
                                        ? null
                                        : () {
                                            unawaited(
                                              Clipboard.setData(
                                                ClipboardData(text: _result),
                                              ),
                                            );
                                            setState(() => _message = '译文已复制。');
                                          },
                                    icon: const Icon(
                                      Icons.copy_outlined,
                                      size: 20,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: strings.speakTranslation,
                                    visualDensity: VisualDensity.compact,
                                    onPressed:
                                        _result.isEmpty || !nativePlatform
                                        ? null
                                        : () =>
                                              _speak(_result, _resultLanguage),
                                    icon: const Icon(
                                      Icons.volume_up_outlined,
                                      size: 20,
                                    ),
                                  ),
                                  if (_ttsPlaying || _ttsPaused)
                                    IconButton(
                                      tooltip: _ttsPaused
                                          ? strings.resumeSpeech
                                          : strings.pauseSpeech,
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _ttsPaused
                                          ? _playback.resume
                                          : _playback.pause,
                                      icon: Icon(
                                        _ttsPaused
                                            ? Icons.play_arrow_rounded
                                            : Icons.pause_rounded,
                                      ),
                                    ),
                                  if (_ttsPlaying || _ttsPaused)
                                    IconButton(
                                      tooltip: strings.stopSpeech,
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _playback.stop,
                                      icon: const Icon(
                                        Icons.stop_circle_outlined,
                                      ),
                                    ),
                                  IconButton(
                                    tooltip: strings.shareTranslation,
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _result.isEmpty ? null : _share,
                                    icon: const Icon(
                                      Icons.share_outlined,
                                      size: 20,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              if (_result.isEmpty && !canTranslate)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    translationMode == TranslationMode.cloud
                                        ? NetworkPolicy.strictOffline
                                              ? strings.cloudBlockedOffline
                                              : strings.configureCloud
                                        : strings.configureTranslation,
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      height: 1.5,
                                    ),
                                  ),
                                )
                              else if (_result.isNotEmpty)
                                SelectableText(
                                  _result,
                                  textDirection:
                                      languageDirection(_resultLanguage) ??
                                      TextDirection.ltr,
                                  style: textTheme.bodyLarge?.copyWith(
                                    fontSize: 16.5,
                                    height: 1.55,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (_message case final message?) ...[
                          const SizedBox(height: 12),
                          LingoraSurface(
                            radius: 16,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  size: 18,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    message,
                                    style: textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (_busy && _showSlowNotice) ...[
                          const SizedBox(height: 10),
                          LingoraSurface(
                            radius: 16,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Text(
                              strings.slowTranslation,
                              style: textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!keyboardVisible)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: LingoraSurface(
                        elevated: true,
                        radius: 999,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _ModeDockButton(
                                icon: Icons.mic_none_rounded,
                                label: strings.speech,
                                onTap:
                                    _model == null ||
                                        _busy ||
                                        _recordingSpeech ||
                                        !nativePlatform
                                    ? null
                                    : _showSpeech,
                              ),
                            ),
                            Expanded(
                              child: _ModeDockButton(
                                icon: Icons.record_voice_over_outlined,
                                label: strings.conversation,
                                onTap:
                                    _model == null ||
                                        _busy ||
                                        _openingConversation ||
                                        !nativePlatform
                                    ? null
                                    : _showConversation,
                              ),
                            ),
                            Expanded(
                              child: _ModeDockButton(
                                icon: Icons.document_scanner_outlined,
                                label: strings.photoTranslation,
                                onTap:
                                    _model == null ||
                                        _busy ||
                                        _openingOcr ||
                                        !nativePlatform
                                    ? null
                                    : _showOcr,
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
    );
  }

  Widget _language(
    String label,
    String selected,
    Map<String, String> languages, {
    required bool source,
  }) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final enabled = !(_busy || _choosingLanguage);
    return Tooltip(
      message: source
          ? AppLocalizations.of(context)!.chooseSourceLanguage
          : AppLocalizations.of(context)!.chooseTargetLanguage,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: enabled
              ? () => _chooseLanguage(source: source, languages: languages)
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        languageName(selected, languages[selected] ?? selected),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.expand_more_rounded,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeDockButton extends StatelessWidget {
  const _ModeDockButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Opacity(
            opacity: enabled ? 1 : 0.42,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: colors.primary),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
