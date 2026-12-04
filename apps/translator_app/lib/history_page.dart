import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide InputDecoration, Text, Tooltip;
import 'package:flutter/services.dart';

import 'history_store.dart';
import 'language_names.dart';
import 'language_picker.dart';
import 'ui_components.dart';
import 'ui_text.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.store, required this.languages});

  final HistoryStore store;
  final Map<String, String> languages;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final _selected = <int>{};
  late Future<List<HistoryEntry>> _entries;
  late Future<bool> _recording;
  late Future<MaintenanceSettings> _maintenance;
  var _query = '';
  var _favorites = false;
  var _updating = false;
  String? _language;
  String? _type;
  DateTime? _date;

  @override
  void initState() {
    super.initState();
    _recording = widget.store.recordingEnabled();
    _maintenance = widget.store.maintenanceSettings();
    _entries = _find();
  }

  Future<List<HistoryEntry>> _find() => widget.store.find(
    query: _query,
    language: _language,
    date: _date,
    favoritesOnly: _favorites,
    type: _type,
  );

  void _filter(VoidCallback change) {
    setState(() {
      change();
      _selected.clear();
      _entries = _find();
    });
  }

  Future<void> _update(Future<void> Function() action) async {
    if (_updating) return;
    setState(() => _updating = true);
    try {
      await action();
      if (!mounted) return;
      setState(() {
        _recording = widget.store.recordingEnabled();
        _maintenance = widget.store.maintenanceSettings();
        _entries = _find();
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法修改本地历史。')));
      }
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _deleteSelected() async {
    final ids = Set<int>.of(_selected);
    if (ids.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除 ${ids.length} 条翻译记录？'),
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
    );
    if (confirmed != true || !mounted) return;
    await _update(() async {
      await widget.store.delete(ids);
      _selected.clear();
    });
  }

  String _label(String code) =>
      languageName(code, widget.languages[code] ?? code);

  Future<void> _exportBackup() => _update(() async {
    final content = await widget.store.exportBackup();
    await FilePicker.platform.saveFile(
      fileName: 'lingora-backup.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
      bytes: utf8.encode(content),
    );
  });

  Future<void> _restoreBackup() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('恢复本地备份？'),
        content: const Text('备份中的历史、收藏、术语和偏好会替换当前设备上的数据。恢复完成前不会改动现有数据。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('选择并恢复'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withReadStream: true,
    );
    if (picked == null) return;
    final file = picked.files.single;
    final stream = file.readStream;
    if (stream == null || file.size > 64 * 1024 * 1024) {
      throw const FormatException('请选择不超过 64 MiB 的备份文件。');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final block in stream) {
      if (bytes.length + block.length > 64 * 1024 * 1024) {
        throw const FormatException('备份文件超过 64 MiB。');
      }
      bytes.add(block);
    }
    await _update(
      () => widget.store.restoreBackup(utf8.decode(bytes.takeBytes())),
    );
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('本地备份已恢复并通过完整性检查。')));
    }
  }

  Future<void> _cleanupNow() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('立即清理过期历史？'),
        content: const Text('收藏记录会保留，其他记录按自动清理周期删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清理'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    var removed = 0;
    await _update(() async {
      removed = await widget.store.cleanupExpired();
    });
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已清理 $removed 条过期历史。')));
    }
  }

  Future<void> _deleteAllData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('永久删除全部个人数据？'),
        content: const Text('本机历史、收藏、术语、语言使用记录和个性化偏好将被清空。已安装模型不会被删除。'),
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
    );
    if (confirmed != true) return;
    await _update(() async {
      _selected.clear();
      await widget.store.deleteAllUserData();
    });
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('全部本地个人数据已删除。')));
    }
  }

  Future<void> _setRetention(int? days) async {
    if (days == null) return;
    await _update(() async {
      final current = await widget.store.maintenanceSettings();
      await widget.store.setMaintenanceSettings((
        retentionDays: days,
        strictOffline: current.strictOffline,
      ));
    });
  }

  @override
  Widget build(BuildContext context) => LingoraBackdrop(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
      title: Text(_selected.isEmpty ? '翻译历史' : '已选 ${_selected.length} 条'),
      actions: [
        if (_selected.isNotEmpty)
          IconButton(
            tooltip: UiText.translateCurrent('删除所选记录'),
            onPressed: _updating ? null : _deleteSelected,
            icon: const Icon(Icons.delete_outline),
          ),
        PopupMenuButton<String>(
          tooltip: UiText.translateCurrent('备份与数据管理'),
          enabled: !_updating,
          onSelected: (value) {
            switch (value) {
              case 'export':
                unawaited(_exportBackup());
                break;
              case 'restore':
                unawaited(_restoreBackup());
                break;
              case 'cleanup':
                unawaited(_cleanupNow());
                break;
              case 'delete':
                unawaited(_deleteAllData());
                break;
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'export', child: Text('导出本地备份')),
            PopupMenuItem(value: 'restore', child: Text('恢复本地备份')),
            PopupMenuItem(value: 'cleanup', child: Text('立即清理过期历史')),
            PopupMenuItem(value: 'delete', child: Text('删除全部个人数据')),
          ],
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverList.list(
                  children: [
                    FutureBuilder<bool>(
                      future: _recording,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) return const Text('无法读取历史设置。');
                        return SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('保存新翻译'),
                          subtitle: const Text('翻译成功后将原文和译文保存在本机。'),
                          value: snapshot.data ?? false,
                          onChanged: _updating || !snapshot.hasData
                              ? null
                              : (enabled) => _update(
                                  () =>
                                      widget.store.setRecordingEnabled(enabled),
                                ),
                        );
                      },
                    ),
                    FutureBuilder<MaintenanceSettings>(
                      future: _maintenance,
                      builder: (context, snapshot) {
                        final settings = snapshot.data;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.auto_delete_outlined),
                          title: const Text('自动清理历史'),
                          subtitle: const Text('收藏记录始终保留'),
                          trailing: DropdownButton<int>(
                            value: settings?.retentionDays,
                            hint: const Text('读取中'),
                            items: const [
                              DropdownMenuItem(value: 0, child: Text('不自动清理')),
                              DropdownMenuItem(value: 7, child: Text('7 天')),
                              DropdownMenuItem(value: 30, child: Text('30 天')),
                              DropdownMenuItem(value: 90, child: Text('90 天')),
                              DropdownMenuItem(value: 365, child: Text('1 年')),
                            ],
                            onChanged: _updating || settings == null
                                ? null
                                : _setRetention,
                          ),
                        );
                      },
                    ),
                    TextField(
                      decoration: InputDecoration(
                        labelText: '搜索原文或译文',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (query) => _filter(() => _query = query),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        FilterChip(
                          label: const Text('仅收藏'),
                          selected: _favorites,
                          onSelected: (selected) =>
                              _filter(() => _favorites = selected),
                        ),
                        for (final type in const [
                          (value: 'text', label: '文本', icon: Icons.translate),
                          (value: 'speech', label: '语音', icon: Icons.mic_none),
                          (
                            value: 'interpretation',
                            label: '同传',
                            icon: Icons.subtitles_outlined,
                          ),
                          (
                            value: 'conversation',
                            label: '对话',
                            icon: Icons.forum_outlined,
                          ),
                          (
                            value: 'ocr',
                            label: '图片',
                            icon: Icons.document_scanner_outlined,
                          ),
                        ])
                          ChoiceChip(
                            avatar: Icon(type.icon, size: 18),
                            label: Text(type.label),
                            selected: _type == type.value,
                            onSelected: (selected) => _filter(
                              () => _type = selected ? type.value : null,
                            ),
                          ),
                        ActionChip(
                          label: Text(
                            _language == null ? '语种' : _label(_language!),
                          ),
                          onPressed: _pickLanguage,
                        ),
                        InputChip(
                          label: Text(
                            _date == null
                                ? '日期'
                                : MaterialLocalizations.of(
                                    context,
                                  ).formatShortDate(_date!),
                          ),
                          onPressed: _pickDate,
                          onDeleted: _date == null
                              ? null
                              : () => _filter(() => _date = null),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
              FutureBuilder<List<HistoryEntry>>(
                future: _entries,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return SliverToBoxAdapter(
                      child: TextButton(
                        onPressed: () => _filter(() {}),
                        child: const Text('历史读取失败，重试'),
                      ),
                    );
                  }
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const SliverToBoxAdapter(
                      child: LinearProgressIndicator(),
                    );
                  }
                  final entries = snapshot.data!;
                  if (entries.isEmpty) {
                    return const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('没有符合条件的翻译记录。'),
                      ),
                    );
                  }
                  return SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    sliver: SliverList.builder(
                      itemCount: entries.length,
                      itemBuilder: (context, index) => _entry(entries[index]),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ),
    ),
  );

  Widget _entry(HistoryEntry entry) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Checkbox(
      value: _selected.contains(entry.id),
      semanticLabel: '选择记录',
      onChanged: _updating
          ? null
          : (selected) => setState(() {
              if (selected == true) {
                _selected.add(entry.id);
              } else {
                _selected.remove(entry.id);
              }
            }),
    ),
    title: Text(entry.target, maxLines: 2, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      '${_label(entry.sourceLanguage)} → ${_label(entry.targetLanguage)}'
      ' · ${_typeLabel(entry.type)}'
      ' · ${MaterialLocalizations.of(context).formatShortDate(entry.created)}'
      '\n${entry.source}',
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    ),
    onTap: () => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          '${_label(entry.sourceLanguage)} → ${_label(entry.targetLanguage)}',
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('原文'),
              SelectableText(
                entry.source,
                textDirection: languageDirection(entry.sourceLanguage),
              ),
              const SizedBox(height: 16),
              const Text('译文'),
              SelectableText(
                entry.target,
                textDirection: languageDirection(entry.targetLanguage),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: entry.target));
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('复制译文'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    ),
    trailing: IconButton(
      tooltip: entry.favorite
          ? UiText.translateCurrent('取消收藏')
          : UiText.translateCurrent('收藏译文'),
      icon: Icon(entry.favorite ? Icons.star : Icons.star_border),
      onPressed: _updating
          ? null
          : () => _update(
              () => widget.store.setFavorite(entry.id, !entry.favorite),
            ),
    ),
  );

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (date != null && mounted) _filter(() => _date = date);
  }

  String _typeLabel(String type) => switch (type) {
    'speech' => '语音',
    'interpretation' => '同传',
    'conversation' => '对话',
    'ocr' => '图片',
    _ => '文本',
  };

  Future<void> _pickLanguage() async {
    final choice = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => LanguagePicker(
          title: '按语种筛选',
          languages: {'': '全部语种', ...widget.languages},
          selected: _language ?? '',
        ),
      ),
    );
    if (choice != null && mounted) {
      _filter(() => _language = choice.isEmpty ? null : choice);
    }
  }
}
