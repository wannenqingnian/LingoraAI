import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import 'package:model_manager/model_manager.dart';
import 'package:model_registry/model_registry.dart';
import 'package:app_core/app_core.dart';
import 'package:design_system/design_system.dart';
import 'package:localization/localization.dart';

class ModelCenter extends StatefulWidget {
  const ModelCenter({
    super.key,
    required this.model,
    required this.installed,
    required this.file,
  });

  final TranslationModel model;
  final bool installed;
  final File file;

  @override
  State<ModelCenter> createState() => _ModelCenterState();
}

class _ModelCenterState extends State<ModelCenter> with WidgetsBindingObserver {
  static const _storage = MethodChannel('app.lingora/model_storage');
  late bool _installed = widget.installed;
  late final _transfer = ModelDownloader(
    source: widget.model.source,
    size: widget.model.sizeBytes,
    partial: File(
      '${widget.file.parent.path}/model-downloads/'
      '${widget.model.id}-${widget.model.sha256Hex}.part',
    ),
    install: widget.model.installStagedModel,
  );
  int _received = 0;
  double _speed = 0;
  bool _busy = false;
  bool _verifying = false;
  bool _confirming = false;
  bool _pauseRequested = false;
  bool _restartRequired = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    try {
      final received = await _transfer.receivedBytes();
      if (mounted && !_busy) setState(() => _received = received);
    } on FileSystemException {
      if (mounted && !_busy) setState(() => _status = '无法读取暂存文件。');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _transfer.pause();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _pause();
    }
  }

  void _pause() {
    if (!_busy || _verifying) return;
    _pauseRequested = true;
    _transfer.pause();
  }

  Future<void> _download() async {
    if (_busy || _confirming) return;
    setState(() => _confirming = true);
    final size = widget.model.sizeBytes;
    final remaining = _received > size ? size : size - _received;
    final restart = _restartRequired;
    final transferSize = restart ? size : remaining;
    try {
      final allowed =
          transferSize == 0 ||
          await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('联网下载模型？'),
                  content: Text(
                    '来源为 ${widget.model.source.host}，还需下载约 ${_amount(transferSize)}。'
                    '翻译内容会继续在设备上处理。',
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
              ) ==
              true;
      if (!allowed || !mounted) return;
      setState(() {
        _busy = true;
        _restartRequired = false;
        _status = null;
      });
      _pauseRequested = false;
      try {
        if (transferSize > 0 && (Platform.isAndroid || Platform.isIOS)) {
          final available = await _storage.invokeMethod<int>('availableBytes');
          if (available != null && available < remaining) {
            throw const FileSystemException('存储空间不足。');
          }
        }
        if (!mounted || _pauseRequested) {
          if (mounted) setState(() => _status = '已暂停，可继续下载。');
          return;
        }
        final installed = await _transfer.download((progress) {
          if (!mounted) return;
          setState(() {
            _received = progress.received;
            _speed = progress.bytesPerSecond;
            _verifying = progress.verifying;
          });
        }, restart: restart);
        if (!mounted) return;
        setState(() {
          _installed = _installed || installed;
          _status = installed ? '模型已安装，SHA-256 校验通过。' : '已暂停，可继续下载。';
        });
      } catch (error) {
        if (mounted) {
          final message = switch (error) {
            ModelRangeUnavailable _ => '服务器未提供续传。可从头下载完整模型。',
            FormatException _ => '校验未通过，请重新下载。',
            HttpException error => error.message,
            FileSystemException error => error.message,
            WifiDownloadRequired error => error.toString(),
            _ => '连接中断，请检查网络后重试。',
          };
          setState(() {
            _restartRequired = error is ModelRangeUnavailable;
            _status = message;
          });
        }
      } finally {
        if (mounted) {
          setState(() {
            _busy = false;
            _verifying = false;
            _speed = 0;
          });
          await _refresh();
        }
      }
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  String _amount(int bytes) {
    const mib = 1024 * 1024;
    if (bytes < mib) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
    return '${(bytes / mib).toStringAsFixed(1)} MiB';
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.model.sizeBytes;
    final remaining = math.max(0, size - _received);
    final eta = _speed > 0 ? (remaining / _speed).ceil() : null;
    return PopScope(
      canPop: !_busy,
      child: LingoraBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('模型中心')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(widget.model.name),
                subtitle: Text(
                  '${_amount(size)} · ${_installed ? '已安装' : '未安装'}',
                ),
                leading: const Icon(Icons.memory),
              ),
              if (_busy || _received > 0) ...[
                LinearProgressIndicator(
                  value: _verifying ? null : (_received / size).clamp(0.0, 1.0),
                ),
                const SizedBox(height: 10),
                Text(
                  _verifying
                      ? '正在校验 SHA-256…'
                      : '${_amount(_received)} / ${_amount(size)}',
                ),
                if (eta != null && !_verifying)
                  Text(
                    '${_amount(_speed.round())}/秒 · 约剩 ${Duration(seconds: eta).inMinutes} 分 ${eta % 60} 秒',
                  ),
                const SizedBox(height: 12),
              ],
              FilledButton(
                onPressed: _busy
                    ? (_verifying ? null : _pause)
                    : (_confirming ? null : _download),
                child: Text(
                  _busy
                      ? (_verifying ? '正在校验' : '暂停下载')
                      : (_restartRequired
                            ? '从头下载'
                            : _received == size
                            ? '校验并安装'
                            : _received > 0
                            ? '继续下载'
                            : (_installed ? '重新下载' : '下载模型')),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy || _confirming
                    ? null
                    : () => Navigator.pop(context, true),
                child: const Text('导入本地 GGUF'),
              ),
              if (_status != null) ...[
                const SizedBox(height: 16),
                Text(_status!),
              ],
            ],
          ),
        ),
        ),
      ),
    );
  }
}
