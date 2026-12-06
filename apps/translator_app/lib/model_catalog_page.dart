import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide InputDecoration, Text, Tooltip;

import 'package:model_manager/model_manager.dart';
import 'package:local_database/local_database.dart';
import 'package:model_registry/model_registry.dart';
import 'package:design_system/design_system.dart';
import 'package:localization/localization.dart';

class ModelCatalogPage extends StatefulWidget {
  const ModelCatalogPage({
    super.key,
    required this.store,
    this.initialFilter,
    this.platformOverride,
  });

  final HistoryStore store;
  final ModelKind? initialFilter;
  final String? platformOverride;

  @override
  State<ModelCatalogPage> createState() => _ModelCatalogPageState();
}

class _ModelCatalogPageState extends State<ModelCatalogPage> {
  static const _installer = CatalogArtifactInstaller();
  static const _repository = ModelCatalogRepository();
  final _downloads = ModelDownloadQueue.shared;

  late ModelKind? _filterKind = widget.initialFilter;

  ModelCatalogPayload? _catalog;
  List<ModelCatalogUpdate> _catalogUpdates = const [];
  ModelUpdateSettings? _settings;
  final _installed = <String, bool>{};
  final _rollback = <String, bool>{};
  List<ModelDownloadEntry> _queue = const [];
  var _loading = true;
  var _checking = false;
  var _catalogRollbackAvailable = false;
  var _editingQueue = false;
  var _wifiOnlyDownloads = false;
  var _savingWifiOnly = false;
  var _mirrorPreference = 'auto';
  var _customPublicKey = '';
  String? _status;

  bool get _busyModel => _editingQueue || _downloads.running;
  int get _received => _downloads.progress?.received ?? 0;
  double get _speed => _downloads.progress?.bytesPerSecond ?? 0;

  String get _platform =>
      widget.platformOverride ??
      (Platform.isAndroid
          ? 'android'
          : Platform.isIOS
          ? 'ios'
          : 'ohos');

  bool _canDownload(ModelArtifact artifact) =>
      artifact.supportsPlatform(_platform) &&
      (artifact.stage == ModelStage.stable ||
          (_settings?.includeExperimental ?? false));

  @override
  void initState() {
    super.initState();
    _status = _downloads.status;
    _downloads.addListener(_downloadChanged);
    unawaited(_loadCatalog());
  }

  @override
  void didUpdateWidget(covariant ModelCatalogPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFilter != oldWidget.initialFilter) {
      _filterKind = widget.initialFilter;
    }
  }

  void _downloadChanged() {
    setState(() {
      _queue = _downloads.entries;
      _status = _downloads.status;
    });
    if (!_downloads.running) unawaited(_refreshInstalled());
  }

  @override
  void dispose() {
    _downloads.removeListener(_downloadChanged);
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    try {
      final settings = await widget.store.modelUpdateSettings();
      final wifiOnlyDownloads = await widget.store.wifiOnlyDownloads();
      final mirrorPreference = await widget.store.mirrorPreference();
      final customPublicKey = await widget.store.customCatalogPublicKey();
      final bundled = await _repository.loadBundled();
      final lastGood = await _repository.loadLastGood(
        publicKey: customPublicKey.isEmpty ? null : customPublicKey,
      );
      final catalog = lastGood == null
          ? bundled
          : _repository.withBundledVoices(lastGood.payload, bundled);
      final catalogRollbackAvailable = await _repository.canRollbackCatalog();
      final catalogUpdates = await _findCatalogUpdates(
        catalog,
        fallbackPrevious: bundled,
        includeExperimental: settings.includeExperimental,
      );
      final queue = await widget.store.modelDownloadQueue();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _wifiOnlyDownloads = wifiOnlyDownloads;
        _mirrorPreference = mirrorPreference;
        _customPublicKey = customPublicKey;
        _queue = _downloads.running ? _downloads.entries : queue;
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
        publicKey: _customPublicKey.isEmpty ? null : _customPublicKey,
      );
      final bundled = await _repository.loadBundled();
      final catalog = _repository.withBundledVoices(signed.payload, bundled);
      final catalogRollbackAvailable = await _repository.canRollbackCatalog();
      final catalogUpdates = await _findCatalogUpdates(
        catalog,
        fallbackPrevious: bundled,
        includeExperimental: settings.includeExperimental,
      );
      if (!mounted) return false;
      setState(() {
        _catalog = catalog;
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

  Future<void> _download(
    List<String> modelIds, {
    String? reinstallId,
    bool allowCandidate = false,
  }) async {
    final catalog = _catalog;
    if (catalog == null || _busyModel || _checking) return;
    var startQueue = false;
    setState(() {
      _editingQueue = true;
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
        if (model.verification != ModelVerification.verified &&
            !allowCandidate) {
          throw FormatException('${model.name} 仍是待验证候选，不能自动加入推荐组合。');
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
      final hasExperimentalOrCandidate = required.any(
        (model) =>
            model.stage == ModelStage.experimental ||
            model.verification == ModelVerification.candidate,
      );
      final choice = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            hasExperimentalOrCandidate ? '下载实验离线 AI 资源？' : '下载离线 AI 资源？',
          ),
          content: Text(
            '将安装 ${required.length} 个资源，共约 ${_amount(total)}。'
            '下载前会检查网络、存储空间、大小和 SHA-256。'
            '资源来自签名目录中的 HTTPS 地址。'
            '${hasExperimentalOrCandidate ? '\n\n注意：包含实验/待验证候选模型，适合尝鲜与评估，仍会执行完整 SHA-256 完整性校验。' : ''}',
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
      if (mounted) setState(() => _editingQueue = false);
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
    setState(() => _editingQueue = true);
    try {
      await widget.store.removeModelDownload(entry);
      await _reloadQueue();
    } catch (error) {
      if (mounted) setState(() => _status = '无法移出下载队列 · $error');
    } finally {
      if (mounted) setState(() => _editingQueue = false);
    }
  }

  Future<void> _runQueue() async {
    final catalog = _catalog;
    if (_busyModel || _checking || catalog == null || _queue.isEmpty) return;
    final restartEntry = _downloads.restartEntry;
    final model = restartEntry == null
        ? null
        : catalog.models
              .where(
                (model) =>
                    model.id == restartEntry.id &&
                    model.sha256 == restartEntry.sha256,
              )
              .firstOrNull;
    var restart = false;
    if (model != null && _queue.contains(restartEntry)) {
      setState(() => _editingQueue = true);
      try {
        restart =
            await showDialog<bool>(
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
            ) ??
            false;
      } finally {
        if (mounted) setState(() => _editingQueue = false);
      }
      if (!mounted || !restart) return;
    }
    await _downloads.run(
      store: widget.store,
      catalog: catalog,
      entries: _queue,
      platform: _platform,
      includeExperimental: _settings?.includeExperimental ?? false,
      restart: restart,
    );
    if (mounted &&
        ModalRoute.of(context)?.isCurrent == true &&
        _downloads.restartEntry != null) {
      await _runQueue();
    }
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
      final bundled = await _repository.loadBundled();
      final catalog = _repository.withBundledVoices(signed.payload, bundled);
      final catalogRollbackAvailable = await _repository.canRollbackCatalog();
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _catalogUpdates = const [];
        _catalogRollbackAvailable = catalogRollbackAvailable;
        _status = '模型目录已恢复到保留版本。';
      });
      final catalogUpdates = await _findCatalogUpdates(
        catalog,
        fallbackPrevious: bundled,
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
    final active = _downloads.active;
    final progress = _downloads.progress;
    final verifying = progress?.verifying ?? false;
    final eta = active != null && _speed > 0 && _received < active.sizeBytes
        ? ' · 约 ${((active.sizeBytes - _received) / _speed).ceil()} 秒'
        : '';
    final ttsOnly = _filterKind == ModelKind.tts;
    final visibleModels = (catalog?.models ?? const <ModelArtifact>[]).where((
      model,
    ) {
      if (_filterKind != null) {
        if (ttsOnly &&
            (model.kind != ModelKind.tts || model.runtime == 'platform')) {
          return false;
        }
        if (!ttsOnly && model.kind != _filterKind) return false;
      }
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
      canPop: !_editingQueue && !_savingWifiOnly,
      child: LingoraBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
          title: Text(ttsOnly ? 'TTS 离线音色' : 'AI 模型与资源'),
          actions: [
            if (_filterKind != null)
              TextButton(
                onPressed: () => setState(() => _filterKind = null),
                child: const Text('全部资源'),
              ),
            if (!ttsOnly) ...[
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
                onPressed: _checking || _busyModel
                    ? null
                    : () => _checkCatalog(),
                icon: const Icon(Icons.sync),
              ),
            ],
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
                      if (catalog != null &&
                          !ttsOnly &&
                          (_checking ||
                              _catalogRollbackAvailable ||
                              _catalogUpdates.isNotEmpty))
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (_checking) const LinearProgressIndicator(),
                                if (_catalogRollbackAvailable) ...[
                                  if (_checking) const SizedBox(height: 10),
                                  OutlinedButton.icon(
                                    onPressed: _checking || _busyModel
                                        ? null
                                        : _rollbackCatalog,
                                    icon: const Icon(
                                      Icons.settings_backup_restore,
                                    ),
                                    label: const Text('回滚上一版目录'),
                                  ),
                                ],
                                if (_catalogUpdates.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    '发现 ${_catalogUpdates.length} 个目录更新',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                  for (final update in _catalogUpdates)
                                    Text(
                                      update.previousVersion == null
                                          ? '${update.artifact.name}：新增 ${update.artifact.version}'
                                          : '${update.artifact.name}：${update.previousVersion} → ${update.artifact.version}',
                                    ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      if (settings != null && Platform.isAndroid)
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('仅通过 Wi‑Fi 下载模型'),
                          value: _wifiOnlyDownloads,
                          onChanged: _busyModel || _savingWifiOnly
                              ? null
                              : _setWifiOnlyDownloads,
                        ),
                      if (active != null && progress != null) ...[
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value: verifying
                              ? null
                              : _received / active.sizeBytes.clamp(1, 1 << 62),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          verifying
                              ? '正在校验 ${active.name}…'
                              : '${_amount(_received)} / '
                                    '${_amount(active.sizeBytes)}'
                                    '${_speed > 0 ? ' · ${_amount(_speed.round())}/秒' : ''}$eta',
                        ),
                        OutlinedButton.icon(
                          onPressed: verifying ? null : _downloads.pause,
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
                      if (!ttsOnly) ...[
                        const SizedBox(height: 8),
                        Text(
                          settings?.includeExperimental ?? false
                              ? '稳定版与实验版'
                              : '稳定版资源',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ],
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
                        const Text('实验/候选资源支持按需下载并校验 SHA-256，不会进入默认推荐组合。'),
                        for (final artifact in candidates)
                          _artifactCard(
                            artifact,
                            catalog!,
                            installed: _installed[artifact.id] ?? false,
                            canRollback: _rollback[artifact.id] ?? false,
                            candidate: true,
                          ),
                      ],
                      if (catalog != null &&
                          catalog.bundles.isNotEmpty &&
                          !ttsOnly) ...[
                        const SizedBox(height: 16),
                        Text(
                          '离线资源组合',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        for (final bundle in catalog.bundles)
                          _bundleTile(bundle, catalog),
                      ],
                      if (settings != null && !ttsOnly) ...[
                        const SizedBox(height: 12),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: const Text('目录设置'),
                          children: [
                            SwitchListTile(
                              title: const Text('启动时自动检查目录'),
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
                              value: settings.includeExperimental,
                              onChanged: _busyModel
                                  ? null
                                  : (value) => _saveSettings((
                                      automaticChecks: settings.automaticChecks,
                                      includeExperimental: value,
                                      catalogUrl: settings.catalogUrl,
                                      channel: value
                                          ? 'experimental'
                                          : 'stable',
                                    )),
                            ),
                            ListTile(
                              title: const Text('下载镜像源偏好'),
                              subtitle: Text(_mirrorLabel(_mirrorPreference)),
                              trailing: DropdownButton<String>(
                                value: _mirrorPreference,
                                underline: const SizedBox.shrink(),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'auto',
                                    child: Text('自动回退'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'huggingface',
                                    child: Text('Hugging Face'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'hfMirror',
                                    child: Text('国内镜像'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'modelscope',
                                    child: Text('ModelScope'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'custom',
                                    child: Text('自定义 CDN'),
                                  ),
                                ],
                                onChanged: _busyModel
                                    ? null
                                    : (value) async {
                                        if (value == null) return;
                                        await widget.store.setMirrorPreference(
                                          value,
                                        );
                                        if (mounted) {
                                          setState(
                                            () => _mirrorPreference = value,
                                          );
                                        }
                                      },
                              ),
                            ),
                            ListTile(
                              title: const Text('自定义模型目录与公钥'),
                              subtitle: Text(
                                settings.catalogUrl.isEmpty
                                    ? '使用内置官方目录'
                                    : settings.catalogUrl,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(Icons.edit_outlined),
                              onTap: _busyModel
                                  ? null
                                  : () => _configureCustomCatalog(settings),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
        ),
        ),
      ),
    );
  }

  String _mirrorLabel(String value) => switch (value) {
    'huggingface' => '优先 Hugging Face，失败自动切换镜像',
    'hfMirror' => '优先国内 hf-mirror，失败自动回退官方源',
    'modelscope' => '优先 ModelScope，失败自动回退',
    'custom' => '优先自定义 CDN 镜像',
    _ => '按可用源顺序自动回退',
  };

  Future<void> _configureCustomCatalog(ModelUpdateSettings settings) async {
    final urlController = TextEditingController(text: settings.catalogUrl);
    final keyController = TextEditingController(text: _customPublicKey);
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('自定义模型目录与公钥'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlController,
                decoration: InputDecoration(
                  labelText: '目录 HTTPS 地址（留空恢复内置）',
                  hintText: 'https://example.com/signed_model_catalog.json',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: keyController,
                decoration: InputDecoration(
                  labelText: '自定义 Ed25519 公钥（可选，Base64）',
                  hintText: '留空使用内置官方信任公钥',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('保存'),
            ),
          ],
        ),
      );
      if (saved != true || !mounted) return;
      final nextUrl = urlController.text.trim();
      final nextKey = keyController.text.trim();
      await widget.store.setCustomCatalogPublicKey(nextKey);
      await _saveSettings((
        automaticChecks: settings.automaticChecks,
        includeExperimental: settings.includeExperimental,
        catalogUrl: nextUrl,
        channel: settings.channel,
      ));
      if (mounted) {
        setState(() {
          _customPublicKey = nextKey;
          _status = '自定义模型目录配置已保存。';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _status = '配置无效 · $error');
    } finally {
      urlController.dispose();
      keyController.dispose();
    }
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
    if (_downloads.active?.id == entry.id) return const Text('正在处理');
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

  String _kindLabel(ModelKind kind) => switch (kind) {
    ModelKind.translation => '文本翻译',
    ModelKind.ocrDetector ||
    ModelKind.ocrRecognizer ||
    ModelKind.ocrOrientation => '文字识别',
    ModelKind.aiOcr => 'AI 拍照识别',
    ModelKind.documentLayout => '版面分析',
    ModelKind.asr => '语音识别',
    ModelKind.tts || ModelKind.voice => '语音朗读',
    ModelKind.vad => '语音检测',
    ModelKind.languageDetection => '语种识别',
    ModelKind.audioDenoise => '音频降噪',
    ModelKind.punctuation => '标点恢复',
    ModelKind.imageInpainting => '图像修复',
    ModelKind.font => '字体资源',
    ModelKind.dictionary => '音素词典',
  };

  String? _artifactSummary(
    ModelArtifact artifact,
    List<String> dependencies,
  ) {
    if (dependencies.length > 1) {
      return '包含 ${dependencies.length} 个关联组件';
    }
    final languages = artifact.languages
        .where(
          (code) =>
              code != 'multilingual' && code != 'installed-voice-locales',
        )
        .toList();
    if (languages.length > 2) {
      return '支持 ${languages.length} 种语言';
    }
    return null;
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
    final summary = _artifactSummary(artifact, dependencies);
    final statusTags = [
      if (artifact.stage == ModelStage.experimental) '实验',
      if (candidate) '待验证',
      if (!compatible) '当前平台未验证',
    ];
    final metadata = [
      _kindLabel(artifact.kind),
      if (artifact.sizeBytes > 0) _amount(artifact.sizeBytes),
      artifact.publisher,
    ].join(' · ');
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
                        metadata,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (statusTags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final tag in statusTags)
                    Chip(
                      label: Text(tag),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                ],
              ),
            ],
            if (summary != null) ...[
              const SizedBox(height: 8),
              Text(
                summary,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.icon(
                  onPressed:
                      !compatible ||
                          _busyModel ||
                          _checking ||
                          artifact.runtime == 'platform'
                      ? null
                      : () => _download(
                          [artifact.id],
                          reinstallId: installed ? artifact.id : null,
                          allowCandidate: candidate,
                        ),
                  icon: Icon(
                    installed ? Icons.refresh : Icons.download_outlined,
                  ),
                  label: Text(
                    installed
                        ? '重新下载安装'
                        : candidate
                        ? '下载实验模型'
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
