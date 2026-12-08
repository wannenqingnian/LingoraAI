import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide InputDecoration, Text, Tooltip;
import 'package:flutter/widgets.dart' as widgets;

import 'package:design_system/design_system.dart';
import 'package:translation_service/translation_service.dart';
import 'package:platform_interface/platform_interface.dart';
import 'engine_manager_page.dart';
import 'package:local_database/local_database.dart';
import 'package:localization/localization.dart';
import 'package:inference_scheduler/inference_scheduler.dart';
import 'package:app_core/app_core.dart';
import 'package:model_registry/model_registry.dart';
import 'model_catalog_page.dart';
import 'package:model_manager/model_manager.dart';
import 'package:asr_service/asr_service.dart';

const _hardwareLabels = {
  'core': '核心',
  'memory': '内存',
  'storage': '剩余存储',
  'battery': '电量',
  'temperature': '温度',
  'threads': '线程',
  'context': '上下文',
  'fps': '帧每秒',
};

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.store,
    required this.modelName,
    required this.modelInstalled,
    required this.initialApiKey,
    required this.onSessionApiKeyChanged,
    required this.onOpenModelCenter,
    required this.onOpenGlossary,
    required this.onOpenStyle,
    required this.onInterfaceLanguageChanged,
    required this.onAutomaticTranslationChanged,
    this.themeSettings = defaultAppThemeSettings,
    this.onThemeSettingsChanged,
  });

  final HistoryStore store;
  final String modelName;
  final bool modelInstalled;
  final String initialApiKey;
  final void Function(String endpoint, String key) onSessionApiKeyChanged;
  final VoidCallback onOpenModelCenter;
  final VoidCallback onOpenGlossary;
  final VoidCallback onOpenStyle;
  final ValueChanged<String> onInterfaceLanguageChanged;
  final ValueChanged<bool> onAutomaticTranslationChanged;
  final AppThemeSettings themeSettings;
  final ValueChanged<AppThemeSettings>? onThemeSettingsChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _tts = const AndroidSpeechService();
  late final TextEditingController _cloudEndpoint;
  late final TextEditingController _cloudProvider;
  late final TextEditingController _cloudModel;
  late final TextEditingController _cloudApiKey;
  Future<bool>? _recording;
  Future<MaintenanceSettings>? _maintenance;
  bool? _vadInstalled;
  bool? _asrInstalled;
  bool? _ocrInstalled;
  bool? _systemOfflineTts;
  List<InstalledTts> _localVoices = const [];
  TtsPreferences? _ttsPreferences;
  DeviceProfile? _device;
  DeviceResourceSnapshot? _resources;
  PerformanceMode _performanceMode = PerformanceMode.automatic;
  bool _experimentalGpu = false;
  TranslationMode _translationMode = TranslationMode.local;
  bool? _automaticTranslation;
  bool _crossSegmentContext = true;
  String? _interfaceLanguage;
  late AppThemeSettings _themeSettings;
  bool _updating = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    _themeSettings = widget.themeSettings;
    _cloudEndpoint = TextEditingController();
    _cloudProvider = TextEditingController();
    _cloudModel = TextEditingController();
    _cloudApiKey = TextEditingController(text: widget.initialApiKey);
    _recording = widget.store.recordingEnabled();
    _maintenance = widget.store.maintenanceSettings();
    _loadTranslationMode();
    unawaited(_loadInterfaceLanguage());
    unawaited(_loadThemeSettings());
    _loadSpeech();
    _loadOcr();
    _loadTts();
    _loadDevice();
  }

  Future<void> _loadInterfaceLanguage() async {
    try {
      final language = await widget.store.interfaceLanguage();
      if (mounted) {
        setState(
          () => _interfaceLanguage = interfaceLanguages.containsKey(language)
              ? language
              : '',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _status = AppLocalizations.of(context)!.languageSaveFailed,
        );
      }
    }
  }

  Future<void> _saveInterfaceLanguage(String language) async {
    setState(() => _updating = true);
    try {
      await widget.store.setInterfaceLanguage(language);
      if (mounted) {
        setState(() => _interfaceLanguage = language);
        widget.onInterfaceLanguageChanged(language);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _status = AppLocalizations.of(context)!.languageSaveFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _loadThemeSettings() async {
    try {
      final saved = await widget.store.themeSettings();
      if (mounted) setState(() => _themeSettings = saved);
    } catch (_) {
      // Keep the current in-memory theme when storage is unavailable.
    }
  }

  void _updateThemeSettings(AppThemeSettings next) {
    setState(() => _themeSettings = next);
    widget.onThemeSettingsChanged?.call(next);
    unawaited(
      widget.store.setThemeSettings(next).catchError((Object error) {
        if (mounted) setState(() => _status = '无法保存主题设置 · $error');
      }),
    );
  }

  @override
  void dispose() {
    _cloudEndpoint.dispose();
    _cloudProvider.dispose();
    _cloudModel.dispose();
    _cloudApiKey.dispose();
    super.dispose();
  }

  Future<void> _loadTranslationMode() async {
    try {
      final settings = await widget.store.translationModeSettings();
      final automaticTranslation = await widget.store
          .automaticTranslationEnabled();
      final crossSegmentContext = await widget.store
          .crossSegmentContextEnabled();
      if (!mounted) return;
      setState(() {
        _translationMode = settings.mode;
        _automaticTranslation = automaticTranslation;
        _crossSegmentContext = crossSegmentContext;
        _cloudEndpoint.text = settings.endpoint;
        _cloudProvider.text = settings.provider;
        _cloudModel.text = settings.model;
      });
    } catch (error) {
      if (mounted) setState(() => _status = '无法读取翻译模式 · $error');
    }
  }

  Future<void> _saveTranslationMode() async {
    final endpoint = _cloudEndpoint.text.trim();
    final key = _cloudApiKey.text;
    setState(() => _updating = true);
    try {
      await widget.store.setTranslationModeSettings((
        mode: _translationMode,
        endpoint: endpoint,
        provider: _cloudProvider.text,
        model: _cloudModel.text,
      ));
      widget.onSessionApiKeyChanged(endpoint, key);
      if (mounted) setState(() => _status = '翻译模式已保存。');
    } catch (error) {
      if (mounted) setState(() => _status = '翻译模式保存失败 · $error');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _saveAutomaticTranslation(bool enabled) async {
    setState(() => _updating = true);
    try {
      await widget.store.setAutomaticTranslationEnabled(enabled);
      widget.onAutomaticTranslationChanged(enabled);
      if (mounted) setState(() => _automaticTranslation = enabled);
    } catch (_) {
      if (mounted) setState(() => _status = '无法保存实时翻译设置。');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  void _clearSessionApiKey() {
    _cloudApiKey.clear();
    widget.onSessionApiKeyChanged('', '');
  }

  Future<void> _loadDevice() async {
    try {
      final storedMode = await widget.store.performanceMode();
      final experimentalGpu = await widget.store.experimentalGpuEnabled();
      final mode = PerformanceMode.values.firstWhere(
        (candidate) => candidate.name == storedMode,
        orElse: () => PerformanceMode.automatic,
      );
      final device = await const DeviceResourceDetector().read();
      final resources = DeviceResourceSnapshot.adapt(
        device,
        mode,
        experimentalGpu: experimentalGpu,
      );
      InferenceRuntimeConfiguration.configure(resources);
      if (mounted) {
        setState(() {
          _performanceMode = mode;
          _experimentalGpu = experimentalGpu;
          _device = device;
          _resources = resources;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = '无法读取硬件资源 · $error');
    }
  }

  void _setPerformanceMode(PerformanceMode mode) {
    final device = _device;
    setState(() {
      _performanceMode = mode;
      if (device != null) {
        _resources = DeviceResourceSnapshot.adapt(
          device,
          mode,
          experimentalGpu: _experimentalGpu,
        );
        InferenceRuntimeConfiguration.configure(_resources!);
      }
    });
    unawaited(
      widget.store.setPerformanceMode(mode.name).catchError((Object error) {
        if (mounted) setState(() => _status = '无法保存推理模式 · $error');
      }),
    );
  }

  void _setExperimentalGpu(bool enabled) {
    final device = _device;
    setState(() {
      _experimentalGpu = enabled;
      if (device != null) {
        _resources = DeviceResourceSnapshot.adapt(
          device,
          _performanceMode,
          experimentalGpu: enabled,
        );
        InferenceRuntimeConfiguration.configure(_resources!);
      }
    });
    LocalEngine.releaseWarmModel();
    unawaited(
      widget.store.setExperimentalGpuEnabled(enabled).catchError((Object error) {
        if (mounted) setState(() => _status = '无法保存 GPU 加速开关 · $error');
      }),
    );
  }

  Future<void> _loadTts() async {
    try {
      final preferences = await widget.store.ttsPreferences();
      if (mounted) setState(() => _ttsPreferences = preferences);
    } catch (error) {
      if (mounted) setState(() => _status = '无法读取语音设置 · $error');
    }
  }

  Future<void> _saveTts(TtsPreferences preferences) async {
    setState(() => _ttsPreferences = preferences);
    try {
      await widget.store.setTtsPreferences(preferences);
    } catch (_) {
      if (mounted) setState(() => _status = '无法保存语音设置。');
    }
  }

  Future<void> _loadSpeech() async {
    try {
      final resources = await SpeechResources.load();
      final vad = resources.byType(SpeechResourceType.vad);
      final asr = resources.byType(SpeechResourceType.asr);
      final vadInstalled =
          vad != null && await SpeechResources.isInstalled(vad);
      final asrInstalled =
          asr != null && await SpeechResources.isInstalled(asr);
      final localVoices = await resources.installedTts();
      final systemOfflineTts = await _tts.offlineAvailable('zh');
      if (mounted) {
        setState(() {
          _vadInstalled = vadInstalled;
          _asrInstalled = asrInstalled;
          _localVoices = localVoices;
          _systemOfflineTts = systemOfflineTts;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = '无法读取语音资源 · $error');
    }
  }

  Future<void> _loadOcr() async {
    try {
      final pack = await OcrModelPack.load();
      final installed = await pack.isInstalled();
      if (mounted) setState(() => _ocrInstalled = installed);
    } catch (error) {
      if (mounted) setState(() => _status = '无法读取 OCR 资源 · $error');
    }
  }

  Future<void> _openCatalog([ModelKind? initialFilter]) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            ModelCatalogPage(store: widget.store, initialFilter: initialFilter),
      ),
    );
    if (!mounted) return;
    await _loadSpeech();
    await _loadOcr();
  }

  Future<void> _setRecording(bool enabled) async {
    setState(() => _updating = true);
    try {
      await widget.store.setRecordingEnabled(enabled);
      if (mounted) setState(() => _recording = Future.value(enabled));
    } catch (_) {
      if (mounted) setState(() => _status = '无法更新历史设置。');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _setStrictOffline(bool enabled) async {
    setState(() => _updating = true);
    try {
      final current = await widget.store.maintenanceSettings();
      final updated = (
        retentionDays: current.retentionDays,
        strictOffline: enabled,
      );
      await widget.store.setMaintenanceSettings(updated);
      NetworkPolicy.strictOffline = enabled;
      if (enabled) await ModelDownloadQueue.shared.pause();
      if (mounted) setState(() => _maintenance = Future.value(updated));
    } catch (_) {
      if (mounted) setState(() => _status = '无法更新离线策略。');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _testTts() async {
    try {
      final preferences = _ttsPreferences;
      final local = await (await SpeechResources.load())
          .installedTtsForLanguage('zh', voice: preferences?.voice);
      final systemOffline = await _tts.offlineAvailable('zh');
      await _tts.speak(
        'Lingora 离线语音已就绪。',
        'zh',
        rate: preferences?.rate ?? 1,
        volume: preferences?.volume ?? 1,
        voice: preferences?.voice,
      );
      if (mounted) {
        setState(() {
          _localVoices = local;
          _systemOfflineTts = systemOffline;
          _status = local.isNotEmpty
              ? '本地 TTS 已开始朗读 · ${local.first.voice.name}。'
              : systemOffline
              ? '已使用系统 TTS 的中文离线音色朗读。'
              : '已使用系统 TTS 朗读，但该音色不能保证严格离线。';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = speechPlaybackError(error));
    }
  }

  Future<void> _exportBackup() async {
    setState(() => _updating = true);
    try {
      final content = await widget.store.exportBackup();
      final path = await FilePicker.platform.saveFile(
        dialogTitle: '导出 Lingora AI 本地备份',
        fileName: 'lingora-backup.json',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (path == null) return;
      await File(path).writeAsString(content, flush: true);
      if (mounted) setState(() => _status = '备份已导出到 $path');
    } catch (error) {
      if (mounted) setState(() => _status = '备份导出失败 · $error');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _restoreBackup() async {
    if (_updating) return;
    setState(() => _updating = true);
    try {
      final selection = await FilePicker.platform.pickFiles(
        dialogTitle: '恢复 Lingora AI 本地备份',
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true,
      );
      if (selection == null) return;
      final file = selection.files.single;
      final bytes = file.bytes;
      if (bytes == null) {
        throw const FormatException('无法读取备份文件。');
      }
      await widget.store.restoreBackup(utf8.decode(bytes));
      await _loadInterfaceLanguage();
      if (mounted && _interfaceLanguage != null) {
        widget.onInterfaceLanguageChanged(_interfaceLanguage!);
      }
      final maintenance = await widget.store.maintenanceSettings();
      final performance = await widget.store.performanceMode();
      final experimentalGpu = await widget.store.experimentalGpuEnabled();
      NetworkPolicy.strictOffline = maintenance.strictOffline;
      if (maintenance.strictOffline) await ModelDownloadQueue.shared.pause();
      _maintenance = Future.value(maintenance);
      _recording = widget.store.recordingEnabled();
      _ttsPreferences = await widget.store.ttsPreferences();
      _performanceMode = PerformanceMode.values.firstWhere(
        (mode) => mode.name == performance,
        orElse: () => PerformanceMode.automatic,
      );
      _experimentalGpu = experimentalGpu;
      final translationMode = await widget.store.translationModeSettings();
      _translationMode = translationMode.mode;
      _automaticTranslation = await widget.store.automaticTranslationEnabled();
      widget.onAutomaticTranslationChanged(_automaticTranslation!);
      _cloudEndpoint.text = translationMode.endpoint;
      _cloudProvider.text = translationMode.provider;
      _cloudModel.text = translationMode.model;
      _clearSessionApiKey();
      final device = _device;
      if (device != null) {
        _resources = DeviceResourceSnapshot.adapt(
          device,
          _performanceMode,
          experimentalGpu: _experimentalGpu,
        );
        InferenceRuntimeConfiguration.configure(_resources!);
      }
      if (mounted) {
        setState(() => _status = '备份已完整校验并恢复。');
      }
    } catch (error) {
      if (mounted) setState(() => _status = '备份恢复失败 · $error');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _deleteAllData() async {
    if (_updating) return;
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('删除全部个人数据？'),
            content: const Text(
              '将删除翻译历史、收藏、术语、翻译偏好、语音设置和语言偏好。'
              '已下载的模型文件不在此处删除。此操作无法撤销。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('永久删除'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    setState(() => _updating = true);
    try {
      await ModelDownloadQueue.shared.pause();
      await widget.store.deleteAllUserData();
      if (mounted) {
        _interfaceLanguage = '';
        widget.onInterfaceLanguageChanged('');
      }
      NetworkPolicy.strictOffline = false;
      _maintenance = widget.store.maintenanceSettings();
      _recording = widget.store.recordingEnabled();
      _ttsPreferences = (
        rate: 1.0,
        volume: 1.0,
        autoSpeak: true,
        voice: 'default',
      );
      _performanceMode = PerformanceMode.automatic;
      _experimentalGpu = false;
      if (_device != null) {
        _resources = DeviceResourceSnapshot.adapt(_device!, _performanceMode);
        InferenceRuntimeConfiguration.configure(_resources!);
      }
      LocalEngine.releaseWarmModel();
      _translationMode = TranslationMode.local;
      _automaticTranslation = true;
      widget.onAutomaticTranslationChanged(true);
      _cloudEndpoint.clear();
      _cloudProvider.clear();
      _cloudModel.clear();
      _clearSessionApiKey();
      _themeSettings = defaultAppThemeSettings;
      widget.onThemeSettingsChanged?.call(defaultAppThemeSettings);
      if (mounted) setState(() => _status = '全部个人数据已删除。');
    } catch (error) {
      if (mounted) setState(() => _status = '删除失败 · $error');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final service = CloudTranslationProvider.forEndpoint(_cloudEndpoint.text);
    final device = _device;
    final resources = _resources;
    return LingoraBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: Text(strings.settings)),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  const LingoraSectionHeader(
                    title: '外观与主题',
                    icon: Icons.palette_outlined,
                  ),
                  LingoraSurface(
                    elevated: true,
                    padding: const EdgeInsets.all(16),
                    child: LingoraThemePicker(
                      settings: _themeSettings,
                      onChanged: _updateThemeSettings,
                    ),
                  ),
                  const SizedBox(height: 20),
                  LingoraSectionHeader(
                    title: strings.interfaceLanguage,
                    icon: Icons.language_rounded,
                  ),
                  LingoraSurface(
                    padding: const EdgeInsets.all(14),
                    child: DropdownButtonHideUnderline(
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: strings.interfaceLanguage,
                          border: const OutlineInputBorder(),
                          prefixIcon: const Icon(Icons.language),
                        ),
                        child: DropdownButton<String>(
                          isDense: true,
                          isExpanded: true,
                          value: _interfaceLanguage,
                          items: [
                            DropdownMenuItem(
                              value: '',
                              child: Text(strings.systemLanguage),
                            ),
                            for (final entry in interfaceLanguages.entries)
                              DropdownMenuItem(
                                value: entry.key,
                                child: widgets.Text(entry.value),
                              ),
                          ],
                          onChanged: _updating || _interfaceLanguage == null
                              ? null
                              : (language) {
                                  if (language != null) {
                                    unawaited(_saveInterfaceLanguage(language));
                                  }
                                },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  LingoraSectionHeader(
                    title: strings.privacy,
                    icon: Icons.shield_outlined,
                  ),
                  LingoraSurface(
                    child: Column(
                      children: [
                        const ListTile(
                          leading: Icon(Icons.offline_bolt_outlined),
                          title: Text('本地离线优先'),
                          subtitle: Text('文本翻译使用设备上的 Hy-MT3 权重。'),
                        ),
                        FutureBuilder<bool>(
                          future: _recording,
                          builder: (context, snapshot) => SwitchListTile(
                            secondary: const Icon(Icons.history),
                            title: const Text('保存翻译历史'),
                            subtitle: const Text('关闭后不保存新产生的文本记录。'),
                            value: snapshot.data ?? false,
                            onChanged: _updating || !snapshot.hasData
                                ? null
                                : _setRecording,
                          ),
                        ),
                        FutureBuilder<MaintenanceSettings>(
                          future: _maintenance,
                          builder: (context, snapshot) => SwitchListTile(
                            secondary: const Icon(Icons.wifi_off_outlined),
                            title: const Text('严格离线模式'),
                            subtitle: const Text('阻止模型目录、模型文件及其他网络请求。'),
                            value: snapshot.data?.strictOffline ?? false,
                            onChanged: _updating || !snapshot.hasData
                                ? null
                                : _setStrictOffline,
                          ),
                        ),
                        ListTile(
                          leading: const Icon(Icons.backup_outlined),
                          title: const Text('导出本地备份'),
                          subtitle: const Text('包含历史、收藏、术语和设置'),
                          trailing: const Icon(Icons.chevron_right),
                          enabled: !_updating,
                          onTap: _exportBackup,
                        ),
                        ListTile(
                          leading: const Icon(Icons.settings_backup_restore),
                          title: const Text('恢复本地备份'),
                          subtitle: const Text('完整校验后才原子替换现有数据'),
                          trailing: const Icon(Icons.chevron_right),
                          enabled: !_updating,
                          onTap: _restoreBackup,
                        ),
                        ListTile(
                          leading: const Icon(Icons.delete_forever_outlined),
                          title: const Text('删除全部个人数据'),
                          subtitle: const Text('保留已下载 AI 模型和运行库'),
                          enabled: !_updating,
                          onTap: _deleteAllData,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  LingoraSectionHeader(
                    title: strings.translationMode,
                    icon: Icons.cloud_sync_outlined,
                  ),
                  LingoraSurface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: Text(strings.automaticTranslation),
                          subtitle: _translationMode == TranslationMode.local
                              ? null
                              : Text(strings.automaticTranslationCloud),
                          value: _automaticTranslation ?? true,
                          onChanged: _updating || _automaticTranslation == null
                              ? null
                              : _saveAutomaticTranslation,
                        ),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('长文本跨段上下文'),
                          subtitle: const Text('分段翻译时参考前文与会话术语，提升长文连贯性'),
                          value: _crossSegmentContext,
                          onChanged: _updating
                              ? null
                              : (enabled) async {
                                  setState(
                                    () => _crossSegmentContext = enabled,
                                  );
                                  try {
                                    await widget.store
                                        .setCrossSegmentContextEnabled(enabled);
                                  } catch (_) {
                                    if (mounted) {
                                      setState(
                                        () => _crossSegmentContext = !enabled,
                                      );
                                    }
                                  }
                                },
                        ),
                        SegmentedButton<TranslationMode>(
                          showSelectedIcon: false,
                          segments: [
                            for (final mode in TranslationMode.values)
                              ButtonSegment(
                                value: mode,
                                label: Text(mode.localizedLabel(strings)),
                              ),
                          ],
                          selected: {_translationMode},
                          onSelectionChanged: _updating
                              ? null
                              : (selection) {
                                  setState(
                                    () => _translationMode = selection.first,
                                  );
                                  unawaited(_saveTranslationMode());
                                },
                        ),
                        if (_translationMode != TranslationMode.local) ...[
                          const SizedBox(height: 16),
                          DropdownButtonFormField<CloudTranslationProvider>(
                            key: ValueKey(service),
                            initialValue: service,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: '在线翻译渠道',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final channel
                                  in CloudTranslationProvider.values)
                                DropdownMenuItem(
                                  value: channel,
                                  child: Text(channel.label),
                                ),
                            ],
                            onChanged: _updating
                                ? null
                                : (channel) {
                                    if (channel == null || channel == service) {
                                      return;
                                    }
                                    setState(() {
                                      _cloudEndpoint.text = channel.endpoint;
                                      _cloudProvider.clear();
                                      _cloudModel.clear();
                                      _cloudApiKey.clear();
                                    });
                                  },
                          ),
                          if (service == CloudTranslationProvider.custom) ...[
                            const SizedBox(height: 12),
                            TextField(
                              controller: _cloudEndpoint,
                              enabled: !_updating,
                              keyboardType: TextInputType.url,
                              autocorrect: false,
                              enableSuggestions: false,
                              onChanged: (_) => _cloudApiKey.clear(),
                              decoration: InputDecoration(
                                labelText: '云端翻译 HTTPS 地址',
                                hintText: 'https://example.com/v1/translate',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _cloudModel,
                              decoration: InputDecoration(
                                labelText: '云端模型标识（可选）',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                          if (service == CloudTranslationProvider.custom ||
                              service == CloudTranslationProvider.microsoft ||
                              service == CloudTranslationProvider.baidu) ...[
                            const SizedBox(height: 12),
                            TextField(
                              controller: _cloudProvider,
                              autocorrect: false,
                              decoration: InputDecoration(
                                labelText: switch (service) {
                                  CloudTranslationProvider.microsoft =>
                                    'Azure 资源区域（全局资源可留空）',
                                  CloudTranslationProvider.baidu => '百度 APP ID',
                                  _ => '服务商标识（可选）',
                                },
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          TextField(
                            controller: _cloudApiKey,
                            enabled: !_updating,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: InputDecoration(
                              labelText:
                                  service == CloudTranslationProvider.custom
                                  ? 'API 密钥（可选）'
                                  : 'API 密钥',
                              helperText: '仅保留在此设备的当前会话，不写入数据库或备份。',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: _updating ? null : _saveTranslationMode,
                            icon: const Icon(Icons.save_outlined),
                            label: const Text('保存云端翻译设置'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const LingoraSectionHeader(
                    title: '硬件与资源调度',
                    icon: Icons.speed_rounded,
                  ),
                  LingoraSurface(
                    padding: const EdgeInsets.all(16),
                    child: resources == null || device == null
                        ? const Text('正在检测 CPU、内存、存储、电量与温度…')
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${device.architecture} · '
                                '${device.cpuCores} '
                                '${UiText.translateCurrent(_hardwareLabels['core']!)} · '
                                '${(device.totalMemoryBytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB '
                                '${UiText.translateCurrent(_hardwareLabels['memory']!)}',
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${UiText.translateCurrent(_hardwareLabels['storage']!)} '
                                '${(device.availableStorageBytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB · '
                                '${UiText.translateCurrent(_hardwareLabels['battery']!)} ${device.batteryPercent}% · '
                                '${UiText.translateCurrent(_hardwareLabels['temperature']!)} ${device.thermalStatus}',
                              ),
                              const SizedBox(height: 12),
                              DropdownButtonFormField<PerformanceMode>(
                                initialValue: _performanceMode,
                                decoration: InputDecoration(
                                  labelText: '推理模式',
                                  border: OutlineInputBorder(),
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: PerformanceMode.automatic,
                                    child: Text('自动'),
                                  ),
                                  DropdownMenuItem(
                                    value: PerformanceMode.batterySaver,
                                    child: Text('省电'),
                                  ),
                                  DropdownMenuItem(
                                    value: PerformanceMode.fast,
                                    child: Text('极速'),
                                  ),
                                  DropdownMenuItem(
                                    value: PerformanceMode.balanced,
                                    child: Text('均衡'),
                                  ),
                                  DropdownMenuItem(
                                    value: PerformanceMode.highAccuracy,
                                    child: Text('高精度'),
                                  ),
                                ],
                                onChanged: (mode) {
                                  if (mode != null) _setPerformanceMode(mode);
                                },
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${resources.inferenceThreads} '
                                '${UiText.translateCurrent(_hardwareLabels['threads']!)} · '
                                '${UiText.translateCurrent(_hardwareLabels['context']!)} ${resources.contextLength} · '
                                'OCR ${resources.ocrFramesPerSecond.toStringAsFixed(1)} '
                                '${UiText.translateCurrent(_hardwareLabels['fps']!)}',
                              ),
                              const SizedBox(height: 4),
                              Text(_hardwareAccelerationSummary(device, resources)),
                              const SizedBox(height: 4),
                              Text(resources.explanation),
                              if (device.inferenceBackends.contains('vulkan')) ...[
                                const SizedBox(height: 8),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('实验性 Vulkan GPU 加速'),
                                  subtitle: const Text(
                                    '默认关闭，使用更快的 CPU 大核调度；如开启后变慢或乱码请关闭。',
                                  ),
                                  value: _experimentalGpu,
                                  onChanged: _setExperimentalGpu,
                                ),
                              ],
                            ],
                          ),
                  ),
                  const SizedBox(height: 20),
                  const LingoraSectionHeader(
                    title: '模型与资源',
                    icon: Icons.memory_rounded,
                  ),
                  LingoraSurface(
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.memory),
                          title: Text(widget.modelName),
                          subtitle: Text(
                            widget.modelInstalled
                                ? (resources?.allowGpuOffload == true &&
                                          device?.inferenceBackends.contains(
                                                'vulkan',
                                              ) ==
                                              true
                                      ? '已安装 · 实验性 Vulkan GPU'
                                      : '已安装 · CPU 大核优化')
                                : '未安装',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: widget.onOpenModelCenter,
                        ),
                        ListTile(
                          leading: const Icon(Icons.apps_outlined),
                          title: const Text('AI 模型与离线资源'),
                          subtitle: const Text('管理离线模型、OCR 与音色包'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _openCatalog,
                        ),
                        ListTile(
                          leading: const Icon(Icons.developer_board_outlined),
                          title: const Text('推理引擎管理'),
                          subtitle: const Text('查看推理引擎版本与更新'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => const EngineManagerPage(),
                            ),
                          ),
                        ),
                        ListTile(
                          leading: const Icon(Icons.menu_book_outlined),
                          title: const Text('术语库与翻译记忆'),
                          subtitle: const Text('自定义专有名词固定译法'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: widget.onOpenGlossary,
                        ),
                        ListTile(
                          leading: const Icon(Icons.tune),
                          title: const Text('翻译风格'),
                          subtitle: const Text('调整译文语气与表达领域'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: widget.onOpenStyle,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const LingoraSectionHeader(
                    title: '语音与识别',
                    icon: Icons.graphic_eq_rounded,
                  ),
                  LingoraSurface(
                    child: Column(
                      children: [
                        _resource(
                          Icons.graphic_eq,
                          'Silero VAD',
                          _vadInstalled,
                          '语音活动检测',
                        ),
                        _resource(
                          Icons.record_voice_over,
                          'ASR 识别模型',
                          _asrInstalled,
                          '安装后才能生成识别文本',
                        ),
                        ListTile(
                          leading: const Icon(Icons.record_voice_over_outlined),
                          title: const Text('本地 TTS 音色'),
                          subtitle: Text(
                            _localVoices.isEmpty
                                ? '未安装 · 点击管理按需下载离线音色'
                                : '${_localVoices.length} 个可选音色 · sherpa-onnx · 严格离线可用',
                          ),
                          trailing: TextButton(
                            onPressed: () => _openCatalog(ModelKind.tts),
                            child: const Text('管理'),
                          ),
                        ),
                        ListTile(
                          leading: const Icon(Icons.volume_up_outlined),
                          title: const Text('系统 TTS 备用'),
                          subtitle: Text(
                            _systemOfflineTts == true
                                ? '检测到中文离线音色 · 可作本地模型备用'
                                : '未确认离线音色 · 严格离线时禁止朗读',
                          ),
                          trailing: TextButton(
                            onPressed: _testTts,
                            child: const Text('测试'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_ttsPreferences case final preferences?) ...[
                    const SizedBox(height: 12),
                    _voiceSelector(preferences),
                    Text(
                      '语速 ${preferences.rate.toStringAsFixed(1)}× · '
                      '音量 ${(preferences.volume * 100).round()}%',
                    ),
                    Slider(
                      value: preferences.rate,
                      min: 0.5,
                      max: 2,
                      divisions: 15,
                      label: '${preferences.rate.toStringAsFixed(1)}×',
                      onChanged: _updating
                          ? null
                          : (value) => setState(
                              () => _ttsPreferences = (
                                rate: value,
                                volume: preferences.volume,
                                autoSpeak: preferences.autoSpeak,
                                voice: preferences.voice,
                              ),
                            ),
                      onChangeEnd: (value) => _saveTts((
                        rate: value,
                        volume: preferences.volume,
                        autoSpeak: preferences.autoSpeak,
                        voice: preferences.voice,
                      )),
                    ),
                    Slider(
                      value: preferences.volume,
                      label: '${(preferences.volume * 100).round()}%',
                      onChanged: _updating
                          ? null
                          : (value) => setState(
                              () => _ttsPreferences = (
                                rate: preferences.rate,
                                volume: value,
                                autoSpeak: preferences.autoSpeak,
                                voice: preferences.voice,
                              ),
                            ),
                      onChangeEnd: (value) => _saveTts((
                        rate: preferences.rate,
                        volume: value,
                        autoSpeak: preferences.autoSpeak,
                        voice: preferences.voice,
                      )),
                    ),
                    SwitchListTile(
                      secondary: const Icon(Icons.volume_up_outlined),
                      title: const Text('翻译后自动朗读'),
                      subtitle: const Text('语音、图片和面对面对话译文完成后朗读'),
                      value: preferences.autoSpeak,
                      onChanged: _updating
                          ? null
                          : (enabled) => _saveTts((
                              rate: preferences.rate,
                              volume: preferences.volume,
                              autoSpeak: enabled,
                              voice: preferences.voice,
                            )),
                    ),
                  ],
                  const SizedBox(height: 20),
                  const LingoraSectionHeader(
                    title: '图片翻译',
                    icon: Icons.document_scanner_outlined,
                  ),
                  LingoraSurface(
                    child: _resource(
                      Icons.document_scanner_outlined,
                      'PP-OCRv6 Small',
                      _ocrInstalled,
                      '文字检测、方向分类与识别',
                    ),
                  ),
                  if (_status case final status?)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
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

  Widget _voiceSelector(TtsPreferences preferences) {
    final choices = <String, String>{'default': '自动选择已安装音色'};
    for (final item in _localVoices) {
      final gender = switch (item.voice.gender) {
        'female' => '女声',
        'male' => '男声',
        _ => '音色',
      };
      final description = item.resource.description;
      choices[item.voice.id] = description == null || description.isEmpty
          ? '${item.voice.name} · $gender'
          : '${item.voice.name} · $gender · $description';
    }
    final selected = choices.containsKey(preferences.voice)
        ? preferences.voice
        : 'default';
    return DropdownButtonFormField<String>(
      initialValue: selected,
      decoration: InputDecoration(
        labelText: '音色',
        border: OutlineInputBorder(),
      ),
      items: [
        for (final choice in choices.entries)
          DropdownMenuItem(value: choice.key, child: Text(choice.value)),
      ],
      onChanged: _updating
          ? null
          : (value) => _saveTts((
              rate: preferences.rate,
              volume: preferences.volume,
              autoSpeak: preferences.autoSpeak,
              voice: value ?? 'default',
            )),
    );
  }

  String _hardwareAccelerationSummary(
    DeviceProfile device,
    DeviceResourceSnapshot resources,
  ) {
    final hasVulkan = device.inferenceBackends.contains('vulkan');
    final hasNnapi = device.inferenceBackends.contains('nnapi');
    final gpuText = !device.hasGpu
        ? 'GPU: 未检测到'
        : !hasVulkan
        ? '翻译: CPU 大核'
        : !_experimentalGpu
        ? device.gpuDevice.isNotEmpty
              ? '翻译: CPU 大核（${device.gpuDevice} GPU 默认关闭）'
              : '翻译: CPU 大核（Vulkan 默认关闭）'
        : !resources.allowGpuOffload
        ? 'GPU 已暂停（省电模式）'
        : device.gpuDevice.isNotEmpty
        ? 'GPU: Vulkan 实验开启 (${device.gpuDevice})'
        : 'GPU: Vulkan 实验开启';
    final npuText = device.hasNpu
        ? device.npuDevice.isNotEmpty
              ? 'NPU: NNAPI (${device.npuDevice})'
              : 'NPU: NNAPI 已启用'
        : hasNnapi
        ? 'NPU/NNAPI: 自适应支持'
        : 'NPU: 未检测到';
    return '$gpuText · $npuText';
  }

  Widget _resource(
    IconData icon,
    String title,
    bool? installed,
    String detail,
  ) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(detail),
    trailing: Chip(
      label: Text(
        installed == null
            ? '检查中'
            : installed
            ? '已安装'
            : '未安装',
      ),
    ),
  );
}
