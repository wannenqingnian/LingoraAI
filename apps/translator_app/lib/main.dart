import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide InputDecoration, Text, Tooltip;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'app_theme.dart';
import 'cloud_translation_client.dart';
import 'cloud_translation_provider.dart';
import 'conversation_page.dart';
import 'device_resources.dart';
import 'glossary.dart';
import 'glossary_page.dart';
import 'history_page.dart';
import 'history_store.dart';
import 'interface_language.dart';
import 'l10n/app_localizations.dart';
import 'language_names.dart';
import 'language_picker.dart';
import 'local_engine.dart';
import 'model_catalog_repository.dart';
import 'model_center.dart';
import 'model_registry.dart';
import 'network_policy.dart';
import 'ocr_page.dart';
import 'settings_page.dart';
import 'speech_page.dart';
import 'speech_service.dart';
import 'translation_plan.dart';
import 'translation_mode.dart';
import 'translation_router.dart';
import 'translation_style.dart';
import 'translation_style_page.dart';
import 'tts_playback.dart';
import 'ui_components.dart';
import 'ui_text.dart';

void main() => runApp(const LingoraApp());

class LingoraApp extends StatefulWidget {
  const LingoraApp({super.key, this.initialTheme});

  final AppThemeSettings? initialTheme;

  @override
  State<LingoraApp> createState() => _LingoraAppState();
}

class _LingoraAppState extends State<LingoraApp> {
  Locale? _locale;
  late AppThemeSettings _themeSettings;

  @override
  void initState() {
    super.initState();
    _themeSettings = widget.initialTheme ?? defaultAppThemeSettings;
  }

  void _setInterfaceLanguage(String tag) {
    final locale = interfaceLocale(tag);
    if (locale != _locale) setState(() => _locale = locale);
  }

  void _setThemeSettings(AppThemeSettings settings) {
    if (settings != _themeSettings) {
      setState(() => _themeSettings = settings);
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Lingora AI',
    debugShowCheckedModeBanner: false,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: _locale,
    builder: (context, child) {
      UiText.activateLocale(
        Localizations.maybeLocaleOf(context) ?? const Locale('zh'),
      );
      return UiText.enableLocalization(child!);
    },
    localeListResolutionCallback: (preferred, supported) =>
        basicLocaleListResolution(
          preferred?.map((locale) {
            return switch (locale) {
              Locale(
                languageCode: 'zh',
                scriptCode: null,
                countryCode: 'TW' || 'HK' || 'MO',
              ) =>
                const Locale.fromSubtags(
                  languageCode: 'zh',
                  scriptCode: 'Hant',
                ),
              _ => locale,
            };
          }).toList(),
          supported,
        ),
    themeMode: _themeSettings.mode,
    theme: LingoraTheme.build(
      style: _themeSettings.style,
      accent: _themeSettings.accent,
      brightness: Brightness.light,
    ),
    darkTheme: LingoraTheme.build(
      style: _themeSettings.style,
      accent: _themeSettings.accent,
      brightness: Brightness.dark,
    ),
    home: TranslatorPage(
      onInterfaceLanguageChanged: _setInterfaceLanguage,
      themeSettings: _themeSettings,
      onThemeSettingsChanged: _setThemeSettings,
    ),
  );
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

class _TranslatorPageState extends State<TranslatorPage> {
  static const _storage = MethodChannel('app.lingora/model_storage');
  static const _translationDebounce = Duration(milliseconds: 650);
  final _input = TextEditingController();
  final _engine = const LocalEngine();
  final _speech = const AndroidSpeechService();
  late final TtsPlaybackController _playback;
  final _recorder = const AndroidAudioRecorder();
  TranslationModel? _model;
  File? _modelFile;
  StreamSubscription<String>? _translation;
  Completer<void>? _translationCancellation;
  Timer? _automaticTranslationTimer;
  TextEditingValue _lastInput = TextEditingValue.empty;
  bool _automaticTranslation = false;
  String _result = '';
  String? _message;
  var _source = 'auto';
  var _target = 'zh';
  var _resultLanguage = 'zh';
  var _installed = false;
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
      final selected = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (context) {
            final strings = AppLocalizations.of(context)!;
            return LanguagePicker(
              title: source
                  ? strings.chooseSourceLanguage
                  : strings.chooseTargetLanguage,
              languages: languages,
              selected: source ? _source : _target,
              pinned: preferences.pinned,
              recent: _incognito ? const [] : preferences.recent,
              onPin: store?.pinLanguage,
            );
          },
        ),
      );
      if (selected == null || !mounted) return;
      setState(() {
        if (source) {
          _source = selected;
        } else {
          _target = selected;
        }
      });
      _scheduleAutomaticTranslation();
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

  Future<void> _showHistory() async {
    setState(() => _openingHistory = true);
    try {
      final store = await _openHistory();
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => HistoryPage(
            store: store,
            languages: {'auto': '自动识别', ...?_model?.languages},
          ),
        ),
      );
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
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => SpeechPage(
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
          ),
        ),
      );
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
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => OcrPage(
            engine: _engine,
            translationModel: model,
            translationModelFile: modelFile,
            store: store,
            languages: model.languages,
            source: _source,
            target: _target,
            preferences: _preferences,
            incognito: _incognito,
          ),
        ),
      );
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
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ConversationPage(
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
          ),
        ),
      );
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
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => SettingsPage(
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
            themeSettings: widget.themeSettings,
            onThemeSettingsChanged: _applyThemeSettings,
          ),
        ),
      );
      if (mounted) {
        await _loadModel();
        await _loadPreferences();
      }
    } catch (error) {
      if (mounted) setState(() => _message = '无法打开设置 · $error');
    } finally {
      if (mounted) setState(() => _openingSettings = false);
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
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => GlossaryPage(
            store: store,
            languages: model.languages,
            source: _source,
            target: _target,
          ),
        ),
      );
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
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => TranslationStylePage(
            initial: _preferences,
            onSave: (preferences) async {
              await store.setTranslationPreferences(preferences);
              if (mounted) setState(() => _preferences = preferences);
            },
          ),
        ),
      );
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
        if (mounted) setState(() => _message = '朗读失败 · $error');
      },
    );
    _input.addListener(_onInputChanged);
    unawaited(_loadModel());
    unawaited(_loadPreferences());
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
    setState(() => _automaticTranslation = enabled);
    _scheduleAutomaticTranslation();
  }

  void _scheduleAutomaticTranslation() {
    _automaticTranslationTimer?.cancel();
    final input = _input.value;
    if (!_automaticTranslation ||
        !_canTranslate ||
        input.text.trim().isEmpty ||
        (input.isComposingRangeValid && !input.composing.isCollapsed)) {
      return;
    }
    _automaticTranslationTimer = Timer(_translationDebounce, () {
      if (mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          !_openingSettings) {
        unawaited(_translate());
      }
    });
  }

  Future<void> _loadPreferences() async {
    try {
      final store = await _openHistory();
      final interfaceLanguage = await store.interfaceLanguage();
      if (mounted) widget.onInterfaceLanguageChanged(interfaceLanguage);
      final savedTheme = await store.themeSettings();
      if (mounted) widget.onThemeSettingsChanged?.call(savedTheme);
      final preferences = await store.translationPreferences();
      final maintenance = await store.maintenanceSettings();
      final ttsPreferences = await store.ttsPreferences();
      final performanceMode = await store.performanceMode();
      final modelUpdates = await store.modelUpdateSettings();
      final translationMode = await store.translationModeSettings();
      NetworkPolicy.strictOffline = maintenance.strictOffline;
      if (mounted) {
        setState(() {
          _preferences = preferences;
          _ttsPreferences = ttsPreferences;
          if (_translationModeSettings != translationMode) {
            _automaticTranslation = false;
            _automaticTranslationTimer?.cancel();
          }
          _translationModeSettings = translationMode;
        });
      }
      try {
        final device = await const DeviceResourceDetector().read();
        final mode = PerformanceMode.values.firstWhere(
          (candidate) => candidate.name == performanceMode,
          orElse: () => PerformanceMode.automatic,
        );
        InferenceRuntimeConfiguration.configure(
          DeviceResourceSnapshot.adapt(device, mode),
        );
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
      final import = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) =>
              ModelCenter(model: model, installed: _installed, file: file),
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
    final sourceLanguage = _source;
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
      final memoryEntries = <({String source, String target})>[];
      if (store != null) {
        for (final segment in plan.segments) {
          if (!mounted || request != _translationRequest) return;
          try {
            final similar = await store.similarTranslations(
              segment.text,
              sourceLanguage: sourceLanguage,
              targetLanguage: targetLanguage,
            );
            memoryEntries.addAll(
              similar.map(
                (entry) => (source: entry.source, target: entry.target),
              ),
            );
          } catch (_) {
            // Translation memory is optional when the local database is absent.
          }
        }
      }
      if (!mounted || request != _translationRequest) return;
      final memories = [
        for (final entry in memoryEntries)
          '`${entry.source}` translates to `${entry.target}`',
      ];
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
        yield* _engine
            .translatePlan(
              localFile.path,
              (
                segments: [
                  for (final segment in plan.segments)
                    (
                      before: segment.before,
                      text: localModel.prompt(
                        targetLanguage,
                        segment.text,
                        source: sourceLanguage,
                        glossary: matchingGlossary(segment.text, terms),
                        memories: memories,
                        preferences: _preferences,
                      ),
                    ),
                ],
                after: plan.after,
              ),
              onSegment: count > 1 ? showSegment : null,
              cancelSignal: cancellation.future,
            )
            .decodeText();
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
                glossary: matchingGlossary(segment.text, terms),
                memories: memoryEntries,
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
  void dispose() {
    _automaticTranslationTimer?.cancel();
    unawaited(_cancelTranslation());
    unawaited(_playback.stop());
    _input.removeListener(_onInputChanged);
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
    final translationMode = _translationModeSettings.mode;
    final modeLabel = translationMode.localizedLabel(strings);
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
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      colors.primary,
                      tokens.accent.glowSecondary,
                    ],
                  ),
                ),
                child: Icon(
                  Icons.translate_rounded,
                  size: 19,
                  color: colors.onPrimary,
                ),
              ),
              const SizedBox(width: 10),
              const Text('Lingora AI'),
            ],
          ),
          actions: [
            IconButton(
              tooltip: '外观与主题',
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
                  : () => setState(() => _incognito = !_incognito),
              icon: const Icon(Icons.visibility_outlined),
              selectedIcon: Icon(Icons.visibility_off, color: colors.primary),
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
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      children: [
                        LingoraSurface(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  color: (_incognito
                                          ? colors.tertiaryContainer
                                          : colors.primaryContainer)
                                      .withValues(alpha: 0.8),
                                ),
                                child: Icon(
                                  _incognito
                                      ? Icons.privacy_tip_outlined
                                      : Icons.shield_outlined,
                                  size: 20,
                                  color: _incognito
                                      ? colors.onTertiaryContainer
                                      : colors.onPrimaryContainer,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 7,
                                          height: 7,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: canTranslate
                                                ? Colors.green
                                                : colors.outline,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            _incognito
                                                ? strings.incognitoModeLabel(
                                                    modeLabel,
                                                  )
                                                : modeLabel,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: textTheme.titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      statusSubtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.bodySmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed:
                                    _busy || _importing || _model == null
                                    ? null
                                    : _importModel,
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: Text(
                                  _installed
                                      ? strings.reimportModel
                                      : strings.importModel,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _QuickToolChip(
                                icon: Icons.memory_rounded,
                                label: strings.modelCenter,
                                onTap:
                                    _busy ||
                                        _importing ||
                                        _openingModelCenter ||
                                        _model == null
                                    ? null
                                    : _showModelCenter,
                              ),
                              const SizedBox(width: 8),
                              _QuickToolChip(
                                icon: Icons.tune_rounded,
                                label: _preferences.isDefault
                                    ? strings.translationStyle
                                    : strings.activeStyle(
                                        _preferences.style.label,
                                      ),
                                active: !_preferences.isDefault,
                                onTap: _busy || _openingStyle
                                    ? null
                                    : _showTranslationStyle,
                              ),
                              const SizedBox(width: 8),
                              _QuickToolChip(
                                icon: Icons.menu_book_outlined,
                                label: strings.glossary,
                                onTap:
                                    _busy ||
                                        _openingGlossary ||
                                        _model == null
                                    ? null
                                    : _showGlossary,
                              ),
                              const SizedBox(width: 8),
                              _QuickToolChip(
                                icon: tokens.isGlass
                                    ? Icons.blur_on_rounded
                                    : Icons.layers_outlined,
                                label: widget.themeSettings.style.label,
                                active: true,
                                onTap: () => showLingoraThemeSheet(
                                  context,
                                  current: widget.themeSettings,
                                  onChanged: _applyThemeSettings,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_busy || _importing) ...[
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: const LinearProgressIndicator(minHeight: 3),
                          ),
                        ],
                        if (languages.isNotEmpty) ...[
                          const SizedBox(height: 14),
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
                                        : () {
                                            setState(() {
                                              final previous = _source;
                                              _source = _target;
                                              _target = previous;
                                            });
                                            _scheduleAutomaticTranslation();
                                          },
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
                        const SizedBox(height: 14),
                        LingoraSurface(
                          elevated: true,
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    strings.sourceText,
                                    style: textTheme.labelMedium?.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (_input.text.isNotEmpty) ...[
                                    Text(
                                      '${_input.text.length}',
                                      style: textTheme.labelSmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    IconButton(
                                      tooltip: '清空',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _busy ? null : _clearInput,
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                      ),
                                    ),
                                  ] else
                                    IconButton(
                                      tooltip: '粘贴',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _busy ? null : _pasteInput,
                                      icon: const Icon(
                                        Icons.content_paste_rounded,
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
                                minLines: 4,
                                maxLines: 10,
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
                                    vertical: 6,
                                  ),
                                ),
                              ),
                              const Divider(),
                              SwitchListTile(
                                dense: true,
                                visualDensity: VisualDensity.compact,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  strings.automaticTranslation,
                                  style: textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                subtitle:
                                    translationMode != TranslationMode.local &&
                                        _cloudAvailable
                                    ? Text(
                                        strings.automaticTranslationCloud,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                      )
                                    : null,
                                value: _automaticTranslation,
                                onChanged:
                                    canTranslate || _automaticTranslation
                                    ? _setAutomaticTranslation
                                    : null,
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  IconButton.outlined(
                                    tooltip: strings.speakSource,
                                    visualDensity: VisualDensity.compact,
                                    onPressed:
                                        _input.text.isEmpty || !nativePlatform
                                        ? null
                                        : () => _speak(_input.text, _source),
                                    icon: const Icon(
                                      Icons.volume_up_outlined,
                                      size: 20,
                                    ),
                                  ),
                                  const Spacer(),
                                  FilledButton.icon(
                                    onPressed: _busy
                                        ? _stop
                                        : canTranslate
                                        ? _translate
                                        : null,
                                    icon: Icon(
                                      _busy
                                          ? Icons.stop_rounded
                                          : Icons.translate_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      _busy ? strings.stop : strings.translate,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        LingoraSurface(
                          tintColor: _result.isNotEmpty && !tokens.isGlass
                              ? colors.primaryContainer.withValues(alpha: 0.32)
                              : null,
                          padding: const EdgeInsets.fromLTRB(16, 12, 12, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.primary.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      strings.targetText,
                                      style: textTheme.labelMedium?.copyWith(
                                        color: colors.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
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
                                            setState(
                                              () => _message = '译文已复制。',
                                            );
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
                              const SizedBox(height: 10),
                              if (_result.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  child: Text(
                                    !canTranslate
                                        ? (translationMode ==
                                                      TranslationMode.cloud &&
                                                  NetworkPolicy.strictOffline
                                              ? strings.cloudBlockedOffline
                                              : translationMode ==
                                                    TranslationMode.cloud
                                              ? strings.configureCloud
                                              : strings.configureTranslation)
                                        : '译文将在这里实时呈现',
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      height: 1.5,
                                    ),
                                  ),
                                )
                              else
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

class _QuickToolChip extends StatelessWidget {
  const _QuickToolChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = LingoraThemeTokens.of(context);
    return LingoraSurface(
      radius: 999,
      tintColor: active
          ? colors.primaryContainer.withValues(
              alpha: tokens.isGlass ? 0.55 : 0.72,
            )
          : null,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: active ? colors.primary : colors.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? colors.onPrimaryContainer : colors.onSurface,
              ),
            ),
          ],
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
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
