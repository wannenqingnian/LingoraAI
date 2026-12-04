import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import 'engine_manager.dart';
import 'model_catalog_repository.dart';
import 'unified_model_catalog.dart';
import 'ui_components.dart';
import 'ui_text.dart';

class EngineManagerPage extends StatefulWidget {
  const EngineManagerPage({super.key});

  @override
  State<EngineManagerPage> createState() => _EngineManagerPageState();
}

class _EngineManagerPageState extends State<EngineManagerPage> {
  static const _manager = EngineManager();
  final _updates = <String, EngineRelease>{};
  final _errors = <String, String>{};
  final _checking = <String>{};
  ModelCatalogPayload? _catalog;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCatalog());
  }

  Future<void> _loadCatalog() async {
    try {
      final catalog = await const ModelCatalogRepository().loadBundled();
      if (mounted) setState(() => _catalog = catalog);
    } on Object {
      // Engine information remains available without a model catalog.
    }
  }

  Future<void> _check(EngineDescriptor engine) async {
    if (_checking.contains(engine.id)) return;
    setState(() => _checking.add(engine.id));
    try {
      final release = await _manager.checkUpdate(engine);
      if (mounted) {
        setState(() {
          _updates[engine.id] = release;
          _errors.remove(engine.id);
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _updates.remove(engine.id);
          _errors[engine.id] = '$error';
        });
      }
    } finally {
      if (mounted) setState(() => _checking.remove(engine.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final name = switch (platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => 'ios',
      _ => 'android',
    };
    return LingoraBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('推理引擎管理')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  '原生推理库随应用或应用商店更新，应用不会下载未经审核的动态库。'
                  '模型、词典和配置可依据签名目录独立更新。',
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (final engine in EngineManager.engines)
              _engineCard(engine, platform: name),
          ],
        ),
      ),
      ),
    );
  }

  Widget _engineCard(EngineDescriptor engine, {required String platform}) {
    final update = _updates[engine.id];
    final error = _errors[engine.id];
    final checking = _checking.contains(engine.id);
    final catalog = _catalog;
    final incompatible = catalog == null
        ? const <ModelArtifact>[]
        : _manager.incompatibleModels(catalog, engine);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    engine.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Chip(
                  label: Text(engine.supports(platform) ? '已启用' : '当前平台未启用'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('版本 ${engine.version} · ${engine.license}'),
            SelectableText(
              'Git Commit ${engine.commit}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            SelectableText(engine.project.toString()),
            if (incompatible.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '有 ${incompatible.length} 个模型要求更高引擎版本，'
                '安装前会阻止误用。',
              ),
            ],
            if (checking)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(),
              ),
            if (update != null) ...[
              const SizedBox(height: 8),
              Text(
                '上游最新版本 ${update.tag} · '
                '${update.publishedAt.toLocal()}',
              ),
              if (update.notes.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('更新日志'),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SelectableText(update.notes),
                    ),
                  ],
                ),
              SelectableText(update.url.toString()),
            ],
            if (error != null) ...[
              const SizedBox(height: 8),
              Text('检查失败 · $error'),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: checking || engine.updateApi == null
                  ? null
                  : () => _check(engine),
              icon: const Icon(Icons.cloud_sync_outlined),
              label: const Text('检查官方上游更新'),
            ),
          ],
        ),
      ),
    );
  }
}
