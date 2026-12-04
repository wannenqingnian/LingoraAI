import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide InputDecoration, Text, Tooltip;
import 'package:flutter/services.dart';

import 'catalog_installer.dart';
import 'history_store.dart';
import 'model_catalog_repository.dart';
import 'model_downloader.dart';
import 'network_policy.dart';
import 'unified_model_catalog.dart';
import 'ui_components.dart';
import 'ui_text.dart';

class ModelCatalogPage extends StatefulWidget {
  const ModelCatalogPage({super.key, required this.store});

  final HistoryStore store;

  @override
  State<ModelCatalogPage> createState() => _ModelCatalogPageState();
}

class _ModelCatalogPageState extends State<ModelCatalogPage>
    with WidgetsBindingObserver {
  static const _storage = MethodChannel('app.lingora/model_storage');
  static const _background = MethodChannel(
    'app.lingora/model_download_background',
  );
  static const _installer = CatalogArtifactInstaller();
  static const _repository = ModelCatalogRepository();

  ModelCatalogPayload? _catalog;
  List<ModelCatalogUpdate> _catalogUpdates = const [];
  ModelUpdateSettings? _settings;
  ModelArtifact? _activeArtifact;
  ModelDownloader? _activeTransfer;
  final _installed = <String, bool>{};
  final _rollback = <String, bool>{};
  List<ModelDownloadEntry> _queue = const [];
  var _loading = true;
  var _checking = false;
  var _catalogRollbackAvailable = false;
  var _busyModel = false;
  var _wifiOnlyDownloads = false;
  var _savingWifiOnly = false;
  var _backgroundActive = false;
  var _pauseRequested = false;
  var _received = 0;
  var _speed = 0.0;
  var _verifying = false;
  String? _status;

  String get _platform => Platform.isAndroid
      ? 'android'
      : Platform.isIOS
      ? 'ios'
      : 'ohos';

  bool _canDownload(ModelArtifact artifact) =>
      artifact.supportsPlatform(_platform) &&
      (artifact.stage == ModelStage.stable ||
          (_settings?.includeExperimental ?? false));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (Platform.isAndroid) {
      _background.setMethodCallHandler((call) async {
        if (call.method == 'stopped' && mounted) _pause();
      });
    }
    unawaited(_loadCatalog());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached ||
        (state == AppLifecycleState.paused && !_backgroundActive)) {
      _pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (Platform.isAndroid) _background.setMethodCallHandler(null);
    _activeTransfer?.pause();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    try {
      final settings = await widget.store.modelUpdateSettings();
      final wifiOnlyDownloads = await widget.store.wifiOnlyDownloads();
      final queue = await widget.store.modelDownloadQueue();
      final bundled = await _repository.loadBundled();
      ModelCatalogPayload catalog = bundled;
      final lastGood = await _repository.loadLastGood();
      if (lastGood != null) catalog = lastGood.payload;
      final catalogRollbackAvailable = await _repository.canRollbackCatalog();
      final catalogUpdates = await _findCatalogUpdates(
        catalog,
        fallbackPrevious: bundled,
        includeExperimental: settings.includeExperimental,
      );
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _wifiOnlyDownloads = wifiOnlyDownloads;
        _queue = queue;
        _catalog = catalog;
        _catalogUpdates = catalogUpdates;
        _catalogRollbackAvailable = catalogRollbackAvailable;
        _loading = false;
      });
      await _refreshInstalled();
      if (settings.automaticChecks && settings.catalogUrl.isNotEmpty) {
        await _checkCatalog(showSuccess: false);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _status = '无法读取模型目录 · $error';
        });
      }
    }
  }

  Future<void> _refreshInstalled() async {
    final catalog = _catalog;
    if (catalog == null) return;
    final values = <String, bool>{};
    for (final artifact in catalog.models) {
      try {
        values[artifact.id] = await _installer.isInstalled(artifact);
        _rollback[artifact.id] = await _installer.canRollback(artifact);
      } on Object {
        values[artifact.id] = false;
        _rollback[artifact.id] = false;
      }
    }
    if (!mounted) return;
    setState(() {
      _installed
        ..clear()
        ..addAll(values);
    });
  }

  Future<void> _saveSettings(ModelUpdateSettings settings) async {
    await widget.store.setModelUpdateSettings(settings);
    final catalog = _catalog;
    final updates = catalog == null
        ? const <ModelCatalogUpdate>[]
        : await _findCatalogUpdates(
            catalog,
            fallbackPrevious: await _repository.loadBundled(),
            includeExperimental: settings.includeExperimental,
          );
    if (mounted) {
      setState(() {
        _settings = settings;
        _catalogUpdates = updates;
      });
    }
  }

  Future<List<ModelCatalogUpdate>> _findCatalogUpdates(
    ModelCatalogPayload current, {
    required ModelCatalogPayload fallbackPrevious,
    required bool includeExperimental,
  }) async {
    final backup = await _repository.loadCatalogBackup();
    return discoverModelCatalogUpdates(
      previous: backup?.payload ?? fallbackPrevious,
      current: current,
      platform: _platform,
      includeExperimental: includeExperimental,
    );
  }

  Future<void> _setWifiOnlyDownloads(bool enabled) async {
    setState(() => _savingWifiOnly = true);
    try {
      await widget.store.setWifiOnlyDownloads(enabled);
      if (mounted) setState(() => _wifiOnlyDownloads = enabled);
    } catch (error) {
      if (mounted) setState(() => _status = '无法保存下载设置 · $error');
    } finally {
      if (mounted) setState(() => _savingWifiOnly = false);
    }
  }

  Future<String?> _editCatalogUrl(String current) async {
    final controller = TextEditingController(text: current);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('签名模型目录地址'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
            hintText: 'https://example.com/model-catalog.json',
            helperText: '仅接受 HTTPS。目录必须由内置公钥对应的 Ed25519 私钥签名。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isEmpty) {
                Navigator.pop(context, '');
                return;
              }
              final uri = Uri.tryParse(text);
              if (uri == null ||
                  uri.scheme != 'https' ||
                  uri.host.isEmpty ||
                  uri.userInfo.isNotEmpty) {
                return;
              }
              Navigator.pop(context, text);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  Future<bool> _checkCatalog({bool showSuccess = true}) async {
    final settings = _settings;
    if (settings == null || _checking || _busyModel) return false;
    if (settings.catalogUrl.isEmpty) {
      final value = await _editCatalogUrl(settings.catalogUrl);
      if (value == null || !mounted) return false;
      final updated = (
        automaticChecks: settings.automaticChecks,
        includeExperimental: settings.includeExperimental,
        catalogUrl: value,
        channel: settings.channel,
      );
      await _saveSettings(updated);
      if (value.isEmpty) return false;
      return _checkCatalog(showSuccess: showSuccess);
    }
    setState(() {
      _checking = true;
      _status = '正在获取并验证签名目录…';
    });
    try {
      final signed = await _repository.fetchAndStage(
        Uri.parse(settings.catalogUrl),
      );
      final catalogRollbackAvailable = await _repository.canRollbackCatalog();
      final catalogUpdates = await _findCatalogUpdates(
        signed.payload,
        fallbackPrevious: await _repository.loadBundled(),
        includeExperimental: settings.includeExperimental,
      );
      if (!mounted) return false;
      setState(() {
        _catalog = signed.payload;
        _catalogUpdates = catalogUpdates;
        _catalogRollbackAvailable = catalogRollbackAvailable;
        _status = showSuccess ? '目录签名有效，已在本地原子保存。' : '模型目录已在后台更新。';
      });
      await _refreshInstalled();
      return true;
    } catch (error) {
      if (mounted) {
        setState(() => _status = '目录检查失败 · $error');
      }
      return false;
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _download(List<String> modelIds, {String? reinstallId}) async {
    final catalog = _catalog;
    if (catalog == null || _busyModel || _checking) return;
    var startQueue = false;
    setState(() {
      _busyModel = true;
      _pauseRequested = false;
      _status = null;
    });
    try {
      final dependencies = catalog.resolveDependencies(modelIds);
      final required = <ModelArtifact>[];
      for (final id in dependencies) {
        final model = catalog.models.firstWhere(
          (candidate) => candidate.id == id,
        );
        if (model.runtime == 'platform') continue;
        if (model.verification != ModelVerification.verified) {
          throw FormatException('${model.name} 仍是待验证候选，不能自动安装。');
        }
        if (!_canDownload(model)) {
          throw FormatException('${model.name} 与当前平台或目录频道不兼容。');
        }
        if (id == reinstallId || !(await _installer.isInstalled(model))) {
          required.add(model);
        }
      }
      if (!mounted) return;
      if (required.isEmpty) {
        setState(() => _status = '所需资源已安装。');
        await _refreshInstalled();
        return;
      }
      final total = required.fold<int>(
        0,
        (sum, model) => sum + model.sizeBytes,
      );
      final choice = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('下载离线 AI 资源？'),
          content: Text(
            '将安装 ${required.length} 个资源，共约 ${_amount(total)}。'
            '下载前会检查网络、存储空间、大小和 SHA-256。'
            '资源来自签名目录中的 HTTPS 地址。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('添加到队列'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('开始队列'),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      await widget.store.enqueueModelDownloads([
        for (final model in required)
          (
            id: model.id,
            sha256: model.sha256,
            reinstall: model.id == reinstallId,
          ),
      ]);
      await _reloadQueue();
      if (mounted) setState(() => _status = '已加入下载队列。');
      startQueue = choice;
    } catch (error) {
      if (mounted) setState(() => _status = '无法加入下载队列 · $error');
    } finally {
      if (mounted) setState(() => _busyModel = false);
    }
    if (startQueue && mounted) await _runQueue();
  }

  Future<void> _reloadQueue() async {
    final queue = await widget.store.modelDownloadQueue();
    if (mounted) setState(() => _queue = queue);
  }

  Future<void> _removeFromQueue(ModelDownloadEntry entry) async {
    if (_busyModel || _checking) return;
    final catalog = _catalog;
    if (catalog == null) return;
    final dependent = _queue.any(
      (other) =>
          other.id != entry.id &&
          catalog.models.any((model) => model.id == other.id) &&
          catalog.resolveDependencies([other.id]).contains(entry.id),
    );
    if (dependent && _installed[entry.id] != true) {
      setState(() => _status = '其他队列项目依赖此资源，请先移出这些项目。');
      return;
    }
    setState(() => _busyModel = true);
    try {
      await widget.store.removeModelDownload(entry);
      await _reloadQueue();
    } catch (error) {
      if (mounted) setState(() => _status = '无法移出下载队列 · $error');
    } finally {
      if (mounted) setState(() => _busyModel = false);
    }
  }

  Future<void> _runQueue() async {
    final catalog = _catalog;
    if (_busyModel || _checking || catalog == null || _queue.isEmpty) return;
    setState(() {
      _busyModel = true;
      _pauseRequested = false;
      _status = null;
    });
    try {
      NetworkPolicy.requireNetwork('模型下载队列');
      final models = {for (final model in catalog.models) model.id: model};
      for (final entry in _queue) {
        if (!mounted || _pauseRequested) break;
        final model = models[entry.id];
        if (model == null || model.sha256 != entry.sha256) {
          throw FormatException('目录已更新，请移出 ${entry.id} 并确认新版本。');
        }
        if (!_canDownload(model)) {
          throw FormatException('${model.name} 与当前平台或目录频道不兼容。');
        }
        if (!entry.reinstall && await _installer.isInstalled(model)) {
          await widget.store.removeModelDownload(entry);
          await _reloadQueue();
          continue;
        }
        for (final id in catalog.resolveDependencies([model.id])) {
          if (id != model.id && !await _installer.isInstalled(models[id]!)) {
            throw FormatException('${model.name} 缺少依赖 ${models[id]!.name}。');
          }
        }

        if (!mounted || _pauseRequested) break;
        final partial = await _installer.partial(model);
        final available = await partial.exists() ? await partial.length() : 0;
        if (!mounted) return;
        if (available == model.sizeBytes) {
          setState(() {
            _activeArtifact = model;
            _received = available;
            _verifying = true;
          });
          try {
            await _installer.install(model, partial);
            if (await partial.exists()) await partial.delete();
            _installed[model.id] = true;
            _status = '${model.name} 已安装并通过完整性校验。';
            await widget.store.removeModelDownload(entry);
            await _reloadQueue();
            continue;
          } on FormatException {
            if (await partial.exists()) await partial.delete();
          }
        }
        if (Platform.isAndroid || Platform.isIOS) {
          final storage = await _storage.invokeMethod<int>('availableBytes');
          final received = await partial.exists() ? await partial.length() : 0;
          final remaining = received <= model.sizeBytes
              ? model.sizeBytes - received
              : model.sizeBytes;
          if (storage != null && storage < remaining) {
            throw const FileSystemException('存储空间不足。');
          }
        }
        final transfer = ModelDownloader(
          source: model.downloadUrl,
          size: model.sizeBytes,
          partial: partial,
          install: (file) => _installer.install(model, file),
        );
        if (Platform.isAndroid && !_backgroundActive) {
          await _background.invokeMethod<void>('start');
          _backgroundActive = true;
        }
        _activeTransfer = transfer;
        if (!mounted || _pauseRequested) return;
        setState(() {
          _activeArtifact = model;
          _received = available;
          _speed = 0;
          _verifying = false;
          _status = '正在准备 ${model.name}…';
        });
        void onProgress(DownloadProgress progress) {
          if (!mounted) return;
          setState(() {
            _received = progress.received;
            _speed = progress.bytesPerSecond;
            _verifying = progress.verifying;
          });
        }

        bool complete;
        try {
          complete = await transfer.download(onProgress);
        } on ModelRangeUnavailable {
          if (!mounted) return;
          if (WidgetsBinding.instance.lifecycleState !=
              AppLifecycleState.resumed) {
            setState(() => _status = '服务器不支持续传，请返回模型中心确认重新下载。');
            break;
          }
          final restart = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('从头下载此资源？'),
              content: Text(
                '服务器不支持续传。重新下载 ${model.name} 需要传输 '
                '${_amount(model.sizeBytes)}。',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('保留进度'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('重新下载'),
                ),
              ],
            ),
          );
          if (!mounted) return;
          complete = restart == true && !_pauseRequested
              ? await transfer.download(onProgress, restart: true)
              : false;
        }
        if (!mounted) return;
        if (!complete) {
          setState(() => _status = '下载已暂停，可从原进度继续。');
          break;
        }
        if (await partial.exists()) await partial.delete();
        _activeTransfer = null;
        _installed[model.id] = true;
        _status = '${model.name} 已安装并通过完整性校验。';
        await widget.store.removeModelDownload(entry);
        await _reloadQueue();
      }
      await _refreshInstalled();
    } catch (error) {
      if (mounted) {
        setState(() {
          _status = switch (error) {
            FormatException error => error.message,
            HttpException error => error.message,
            FileSystemException error => error.message,
            _ => '下载或安装失败 · $error',
          };
        });
      }
    } finally {
      _activeTransfer = null;
      if (_backgroundActive) {
        try {
          await _background.invokeMethod<void>('stop');
        } on PlatformException catch (error) {
          if (mounted) {
            setState(() => _status = '无法关闭后台下载服务 · ${error.message}');
          }
        } finally {
          _backgroundActive = false;
        }
      }
      if (mounted) {
        setState(() {
          _busyModel = false;
          _activeArtifact = null;
          _speed = 0;
          _verifying = false;
        });
      }
    }
  }

  void _pause() {
    if (!_busyModel) return;
    _pauseRequested = true;
    _activeTransfer?.pause();
    setState(() => _status = '正在暂停，可保留已下载进度。');
  }

  Future<void> _remove(ModelArtifact artifact) async {
    if (_busyModel) return;
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('删除本地模型？'),
            content: Text('将删除 ${artifact.name} 及其暂存文件。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('删除'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    try {
      await _installer.remove(artifact);
      await _refreshInstalled();
      if (mounted) setState(() => _status = '${artifact.name} 已删除。');
    } catch (error) {
      if (mounted) setState(() => _status = '删除失败 · $error');
    }
  }

  Future<void> _rollbackModel(ModelArtifact artifact) async {
    if (_busyModel) return;
    try {
      await _installer.rollback(artifact);
      await _refreshInstalled();
      if (mounted) setState(() => _status = '${artifact.name} 已回滚到保留版本。');
    } catch (error) {
      if (mounted) setState(() => _status = '回滚失败 · $error');
    }
  }

  Future<void> _rollbackCatalog() async {
    if (_busyModel || _checking) return;
    setState(() {
      _checking = true;
      _status = '正在恢复上一版模型目录…';
    });
    try {
      final signed = await _repository.rollbackCatalog();
      final catalogRollbackAvailable = await _repository.canRollbackCatalog();
      if (!mounted) return;
      setState(() {
        _catalog = signed.payload;
        _catalogUpdates = const [];
        _catalogRollbackAvailable = catalogRollbackAvailable;
        _status = '模型目录已恢复到保留版本。';
      });
      final catalogUpdates = await _findCatalogUpdates(
        signed.payload,
        fallbackPrevious: await _repository.loadBundled(),
        includeExperimental: _settings?.includeExperimental ?? false,
      );
      if (mounted) setState(() => _catalogUpdates = catalogUpdates);
      await _refreshInstalled();
    } catch (error) {
      if (mounted) setState(() => _status = '目录回滚失败 · $error');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  String _amount(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KiB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GiB';
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    final settings = _settings;
    final active = _activeArtifact;
    final eta = active != null && _speed > 0 && _received < active.sizeBytes
        ? ' · 约 ${((active.sizeBytes - _received) / _speed).ceil()} 秒'
        : '';
    final visibleModels = (catalog?.models ?? const <ModelArtifact>[]).where((
      model,
    ) {
      if (settings?.includeExperimental ?? false) return true;
      return model.stage == ModelStage.stable;
    }).toList();
    final models = visibleModels
        .where((model) => model.verification == ModelVerification.verified)
        .toList();
    final candidates = visibleModels
        .where((model) => model.verification == ModelVerification.candidate)
        .toList();
    return PopScope(
      canPop: !_busyModel && !_savingWifiOnly,
      child: LingoraBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
          title: const Text('AI 模型与资源'),
          actions: [
            IconButton(
              tooltip: UiText.translateCurrent('设置签名目录'),
              onPressed: _busyModel
                  ? null
                  : () async {
                      final value = await _editCatalogUrl(
                        settings?.catalogUrl ?? '',
                      );
                      if (value == null || settings == null || !mounted) {
                        return;
                      }
                      await _saveSettings((
                        automaticChecks: settings.automaticChecks,
                        includeExperimental: settings.includeExperimental,
                        catalogUrl: value,
                        channel: settings.channel,
                      ));
                    },
              icon: const Icon(Icons.link),
            ),
            IconButton(
              tooltip: UiText.translateCurrent('检查签名目录更新'),
              onPressed: _checking || _busyModel ? null : () => _checkCatalog(),
              icon: const Icon(Icons.sync),
            ),
          ],
        ),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: () async {
                    await _checkCatalog(showSuccess: false);
                    await _refreshInstalled();
                  },
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (catalog != null)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.verified_user_outlined),
                                    SizedBox(width: 8),
                                    Text('远程目录使用 Ed25519 签名验证'),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '目录生成于 ${catalog.generatedAt.toLocal()}，'
                                  '共 ${catalog.models.length} 个资源、'
                                  '${catalog.bundles.length} 个场景包。',
                                ),
                                if (_checking)
                                  const Padding(
                                    padding: EdgeInsets.only(top: 12),
                                    child: LinearProgressIndicator(),
                                  ),
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed:
                                      _checking ||
                                          _busyModel ||
                                          !_catalogRollbackAvailable
                                      ? null
                                      : _rollbackCatalog,
                                  icon: const Icon(
                                    Icons.settings_backup_restore,
                                  ),
                                  label: Text(
                                    _catalogRollbackAvailable
                                        ? '回滚上一版目录'
                                        : '暂无可回滚目录',
                                  ),
                                ),
                                if (_catalogUpdates.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    '发现 ${_catalogUpdates.length} 个目录更新候选',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                  for (final update in _catalogUpdates)
                                    Text(
                                      update.previousVersion == null
                                          ? '${update.artifact.name}：新增 '
                                                '${update.artifact.version}'
                                          : '${update.artifact.name}：'
                                                '${update.previousVersion} → '
                                                '${update.artifact.version}',
                                    ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      if (settings != null) ...[
                        if (Platform.isAndroid)
                          SwitchListTile(
                            title: const Text('仅通过 Wi‑Fi 下载模型'),
                            subtitle: const Text('Wi‑Fi 不可用时保留下载进度'),
                            value: _wifiOnlyDownloads,
                            onChanged: _busyModel || _savingWifiOnly
                                ? null
                                : _setWifiOnlyDownloads,
                          ),
                        SwitchListTile(
                          title: const Text('启动时自动检查目录'),
                          subtitle: const Text('严格离线模式下不会发起网络请求'),
                          value: settings.automaticChecks,
                          onChanged: _busyModel
                              ? null
                              : (value) => _saveSettings((
                                  automaticChecks: value,
                                  includeExperimental:
                                      settings.includeExperimental,
                                  catalogUrl: settings.catalogUrl,
                                  channel: settings.channel,
                                )),
                        ),
                        SwitchListTile(
                          title: const Text('显示实验版资源'),
                          subtitle: const Text('实验版仍需通过完整校验后才会安装'),
                          value: settings.includeExperimental,
                          onChanged: _busyModel
                              ? null
                              : (value) => _saveSettings((
                                  automaticChecks: settings.automaticChecks,
                                  includeExperimental: value,
                                  catalogUrl: settings.catalogUrl,
                                  channel: value ? 'experimental' : 'stable',
                                )),
                        ),
                      ],
                      if (_busyModel && active != null) ...[
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value: _verifying
                              ? null
                              : _received / active.sizeBytes.clamp(1, 1 << 62),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _verifying
                              ? '正在校验 ${active.name}…'
                              : '${_amount(_received)} / '
                                    '${_amount(active.sizeBytes)}'
                                    '${_speed > 0 ? ' · ${_amount(_speed.round())}/秒' : ''}$eta',
                        ),
                        OutlinedButton.icon(
                          onPressed: _verifying ? null : _pause,
                          icon: const Icon(Icons.pause),
                          label: const Text('暂停下载'),
                        ),
                      ],
                      if (_status != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(_status!),
                        ),
                      if (catalog != null && _queue.isNotEmpty)
                        _downloadQueue(catalog),
                      const SizedBox(height: 8),
                      Text(
                        settings?.includeExperimental ?? false
                            ? '稳定版与实验版'
                            : '稳定版资源',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      for (final artifact in models)
                        _artifactCard(
                          artifact,
                          catalog!,
                          installed: _installed[artifact.id] ?? false,
                          canRollback: _rollback[artifact.id] ?? false,
                        ),
                      if (candidates.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          '待验证候选资源',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const Text('候选资源不会进入正式推荐安装列表。'),
                        for (final artifact in candidates)
                          _artifactCard(
                            artifact,
                            catalog!,
                            installed: _installed[artifact.id] ?? false,
                            canRollback: _rollback[artifact.id] ?? false,
                            candidate: true,
                          ),
                      ],
                      if (catalog != null && catalog.bundles.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          '离线资源组合',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        for (final bundle in catalog.bundles)
                          _bundleTile(bundle, catalog),
                      ],
                    ],
                  ),
                ),
        ),
        ),
      ),
    );
  }

  Widget _downloadQueue(ModelCatalogPayload catalog) {
    final models = {for (final model in catalog.models) model.id: model};
    return Card(
      child: Column(
        children: [
          ListTile(
            title: Text('下载队列（${_queue.length}）'),
            subtitle: Platform.isAndroid ? const Text('下载开始后可切到后台') : null,
            trailing: TextButton(
              onPressed: _busyModel || _checking ? null : _runQueue,
              child: const Text('继续队列'),
            ),
          ),
          for (final entry in _queue)
            ListTile(
              title: Text(models[entry.id]?.name ?? entry.id),
              subtitle: _queueStatus(entry, models[entry.id]),
              trailing: IconButton(
                tooltip: UiText.translateCurrent('移出队列'),
                onPressed: _busyModel || _checking
                    ? null
                    : () => _removeFromQueue(entry),
                icon: const Icon(Icons.close),
              ),
            ),
        ],
      ),
    );
  }

  Widget? _queueStatus(ModelDownloadEntry entry, ModelArtifact? artifact) {
    if (artifact?.sha256 != entry.sha256) {
      return const Text('目录版本已变更');
    }
    if (_activeArtifact?.id == entry.id) return const Text('正在处理');
    return null;
  }

  Widget _bundleTile(ModelBundle bundle, ModelCatalogPayload catalog) {
    final ids = catalog.resolveDependencies(bundle.modelIds).toSet();
    final resources = catalog.models.where(
      (model) => ids.contains(model.id) && model.runtime != 'platform',
    );
    final compatible = resources.every(_canDownload);
    final installed = resources.every((model) => _installed[model.id] == true);
    return ListTile(
      leading: const Icon(Icons.inventory_2_outlined),
      title: Text(bundle.name),
      subtitle: Text(
        compatible
            ? '${resources.length} 个离线资源 · ${bundle.capabilities.join('、')}'
            : '当前平台或目录频道缺少兼容资源',
      ),
      trailing: TextButton(
        onPressed: _busyModel || _checking || !compatible || installed
            ? null
            : () => _download(bundle.modelIds),
        child: Text(installed ? '已安装' : '安装资源包'),
      ),
    );
  }

  Widget _artifactCard(
    ModelArtifact artifact,
    ModelCatalogPayload catalog, {
    required bool installed,
    required bool canRollback,
    bool candidate = false,
  }) {
    final compatible = _canDownload(artifact);
    final dependencies = catalog.resolveDependencies([artifact.id]);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  installed ? Icons.check_circle : Icons.download_for_offline,
                  color: installed
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        artifact.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${artifact.publisher} · ${artifact.version} · '
                        '${artifact.stage.name}',
                      ),
                    ],
                  ),
                ),
                if (artifact.stage == ModelStage.experimental)
                  const Chip(label: Text('实验')),
                if (candidate) const Chip(label: Text('待验证')),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(label: Text(artifact.kind.name)),
                Chip(label: Text(artifact.runtime)),
                Chip(label: Text(_amount(artifact.sizeBytes))),
                Chip(label: Text(artifact.license)),
                if (!compatible) const Chip(label: Text('当前平台未验证')),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              dependencies.length > 1
                  ? '按需同时安装 ${dependencies.length} 个依赖模型。'
                  : artifact.changelog,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.icon(
                  onPressed:
                      candidate ||
                          !compatible ||
                          _busyModel ||
                          _checking ||
                          artifact.runtime == 'platform'
                      ? null
                      : () => _download([
                          artifact.id,
                        ], reinstallId: installed ? artifact.id : null),
                  icon: Icon(
                    installed ? Icons.refresh : Icons.download_outlined,
                  ),
                  label: Text(
                    candidate
                        ? '等待验证'
                        : installed
                        ? '重新下载安装'
                        : '下载并安装',
                  ),
                ),
                if (installed && artifact.runtime != 'platform')
                  OutlinedButton(
                    onPressed: _busyModel ? null : () => _remove(artifact),
                    child: const Text('删除'),
                  ),
                if (canRollback)
                  TextButton(
                    onPressed: _busyModel
                        ? null
                        : () => _rollbackModel(artifact),
                    child: const Text('回滚旧版'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
