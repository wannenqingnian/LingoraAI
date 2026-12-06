import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'catalog_installer.dart';
import 'package:local_database/local_database.dart';
import 'model_downloader.dart';
import 'package:app_core/app_core.dart';
import 'package:model_registry/model_registry.dart';

/// Runs the resource queue for the application, independently of its page.
final class ModelDownloadQueue extends ChangeNotifier
    with WidgetsBindingObserver {
  static final shared = ModelDownloadQueue();
  static const _storage = MethodChannel('app.lingora/model_storage');
  static const _background = MethodChannel(
    'app.lingora/model_download_background',
  );
  static const _installer = CatalogArtifactInstaller();

  Completer<void>? _completion;
  ModelDownloader? _transfer;
  var _backgroundActive = false;
  var _pauseRequested = false;
  List<ModelDownloadEntry> _entries = const [];
  ModelArtifact? _active;
  DownloadProgress? _progress;
  ModelDownloadEntry? _restartEntry;
  String? _status;
  var _translationModelRevision = 0;

  bool get running => _completion != null;
  List<ModelDownloadEntry> get entries => _entries;
  ModelArtifact? get active => _active;
  DownloadProgress? get progress => _progress;
  ModelDownloadEntry? get restartEntry => _restartEntry;
  String? get status => _status;
  int get translationModelRevision => _translationModelRevision;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached ||
        (state == AppLifecycleState.paused && !_backgroundActive)) {
      unawaited(pause());
    }
  }

  Future<void> pause() async {
    final completion = _completion;
    if (completion == null) return;
    _pauseRequested = true;
    _transfer?.pause();
    _status = '正在暂停，可保留已下载进度。';
    notifyListeners();
    await completion.future;
  }

  Future<void> run({
    required HistoryStore store,
    required ModelCatalogPayload catalog,
    required List<ModelDownloadEntry> entries,
    required String platform,
    required bool includeExperimental,
    bool restart = false,
  }) async {
    if (running || entries.isEmpty) return;
    final restartEntry = restart ? _restartEntry : null;
    final completion = Completer<void>();
    _completion = completion;
    _entries = List.unmodifiable(entries);
    _pauseRequested = false;
    _restartEntry = null;
    _status = null;
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    if (Platform.isAndroid) {
      _background.setMethodCallHandler((call) async {
        if (call.method == 'stopped') unawaited(pause());
      });
    }
    notifyListeners();

    try {
      NetworkPolicy.requireNetwork('模型下载队列');
      final models = {for (final model in catalog.models) model.id: model};
      for (final entry in entries) {
        if (_pauseRequested) break;
        final model = models[entry.id];
        if (model == null || model.sha256 != entry.sha256) {
          throw FormatException('目录已更新，请移出 ${entry.id} 并确认新版本。');
        }
        if (!model.supportsPlatform(platform) ||
            (!includeExperimental && model.stage != ModelStage.stable)) {
          throw FormatException('${model.name} 与当前平台或目录频道不兼容。');
        }
        if (!entry.reinstall && await _installer.isInstalled(model)) {
          await _markComplete(store, entry, model, verified: false);
          continue;
        }
        for (final id in catalog.resolveDependencies([model.id])) {
          if (id != model.id && !await _installer.isInstalled(models[id]!)) {
            throw FormatException('${model.name} 缺少依赖 ${models[id]!.name}。');
          }
        }

        final partial = await _installer.partial(model);
        var available = await partial.exists() ? await partial.length() : 0;
        if (_pauseRequested) break;
        _active = model;
        if (available == model.sizeBytes) {
          _updateProgress((
            received: available,
            bytesPerSecond: 0,
            verifying: true,
          ));
          try {
            await _installer.install(model, partial);
            if (await partial.exists()) await partial.delete();
            await _markComplete(store, entry, model);
            continue;
          } on FormatException {
            if (await partial.exists()) await partial.delete();
            available = 0;
          }
        }
        if (_pauseRequested) break;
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
        if (Platform.isAndroid && !_backgroundActive && !_pauseRequested) {
          await _background.invokeMethod<void>('start');
          _backgroundActive = true;
        }
        if (_pauseRequested) break;
        final mirrorPref = await store.mirrorPreference();
        final candidates = model.downloadCandidates(
          mirrorPreference: mirrorPref,
        );
        final transfer = ModelDownloader(
          source: candidates.first,
          fallbackSources: candidates.skip(1).toList(),
          size: model.sizeBytes,
          partial: partial,
          install: (file) => _installer.install(model, file),
        );
        _transfer = transfer;
        _status = '正在准备 ${model.name}…';
        _updateProgress((
          received: available,
          bytesPerSecond: 0,
          verifying: false,
        ));
        if (_pauseRequested) break;

        final bool complete;
        try {
          complete = await transfer.download(
            _updateProgress,
            restart: restartEntry == entry,
          );
        } on ModelRangeUnavailable {
          _restartEntry = entry;
          _status = '服务器不支持续传，请返回模型中心确认重新下载。';
          break;
        }
        if (!complete) break;
        if (await partial.exists()) await partial.delete();
        await _markComplete(store, entry, model);
      }
      if (_pauseRequested && _entries.isNotEmpty) {
        _status = '下载已暂停，可从原进度继续。';
      }
    } catch (error) {
      _status = switch (error) {
        FormatException error => error.message,
        HttpException error => error.message,
        FileSystemException error => error.message,
        HandshakeException _ => '安全连接握手中断，请检查网络或代理后重试。',
        SocketException _ => '网络连接失败，请检查网络设置后重试。',
        TimeoutException _ => '下载请求超时，请检查网络后点击继续队列。',
        _ => '下载或安装失败 · $error',
      };
    } finally {
      _transfer = null;
      if (_backgroundActive) {
        try {
          await _background.invokeMethod<void>('stop');
        } on PlatformException catch (error) {
          _status = '无法关闭后台下载服务 · ${error.message}';
        } finally {
          _backgroundActive = false;
        }
      }
      if (Platform.isAndroid) _background.setMethodCallHandler(null);
      binding.removeObserver(this);
      _active = null;
      _progress = null;
      _completion = null;
      completion.complete();
      notifyListeners();
    }
  }

  void _updateProgress(DownloadProgress progress) {
    _progress = progress;
    notifyListeners();
  }

  Future<void> _markComplete(
    HistoryStore store,
    ModelDownloadEntry entry,
    ModelArtifact model, {
    bool verified = true,
  }) async {
    await store.removeModelDownload(entry);
    _entries = List.unmodifiable(_entries.where((item) => item != entry));
    _active = null;
    _progress = null;
    _status = verified ? '${model.name} 已安装并通过完整性校验。' : '所需资源已安装。';
    if (model.kind == ModelKind.translation) _translationModelRevision++;
    notifyListeners();
  }
}
