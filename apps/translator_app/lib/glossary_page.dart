import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide InputDecoration, Text, Tooltip;

import 'package:translation_memory/translation_memory.dart';
import 'package:local_database/local_database.dart';
import 'package:localization/localization.dart';
import 'language_picker.dart';
import 'package:design_system/design_system.dart';

class GlossaryPage extends StatefulWidget {
  const GlossaryPage({
    super.key,
    required this.store,
    required this.languages,
    required this.source,
    required this.target,
  });

  final HistoryStore store;
  final Map<String, String> languages;
  final String source;
  final String target;

  @override
  State<GlossaryPage> createState() => _GlossaryPageState();
}

class _GlossaryPageState extends State<GlossaryPage> {
  late var _entries = widget.store.glossaryEntries();
  var _busy = false;

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
      if (mounted) setState(() => _entries = widget.store.glossaryEntries());
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is FormatException ? error.message : '操作失败。请检查重复词条或文件访问权限。',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([({int id, GlossaryTerm term})? entry]) async {
    final term = await Navigator.of(context).push<GlossaryTerm>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _TermEditor(
          languages: widget.languages,
          source: entry?.term.sourceLanguage ?? widget.source,
          target: entry?.term.targetLanguage ?? widget.target,
          entry: entry?.term,
        ),
      ),
    );
    if (mounted && term != null) {
      await _run(() => widget.store.saveGlossaryTerm(term, id: entry?.id));
    }
  }

  Future<void> _delete(int id, String source) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除术语「$source」？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _run(() => widget.store.deleteGlossaryTerm(id));
    }
  }

  Future<void> _import() => _run(() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json', 'csv', 'tmx', 'tbx'],
      withReadStream: true,
    );
    if (picked == null) return;
    final file = picked.files.single;
    final stream = file.readStream;
    if (stream == null || file.size > glossaryFileLimit) {
      throw const FormatException('请选择不超过 1 MiB 的术语文件。');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final block in stream) {
      if (bytes.length + block.length > glossaryFileLimit) {
        throw const FormatException('术语文件超出 1 MiB。');
      }
      bytes.add(block);
    }
    final extension =
        file.extension?.toLowerCase() ??
        file.name.split('.').last.toLowerCase();
    final terms = decodeGlossaryFile(
      utf8.decode(bytes.takeBytes()),
      widget.languages.keys.toSet(),
      extension: extension,
    );
    await widget.store.importGlossary(terms);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('导入完成，已有的同组同名术语保留。')));
    }
  });

  Future<void> _export() => _run(() async {
    final entries = await widget.store.glossaryEntries();
    if (!mounted) return;
    final extension = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('选择术语导出格式'),
        children: [
          for (final format in const [
            ('JSON', 'json'),
            ('CSV', 'csv'),
            ('TMX', 'tmx'),
            ('TBX', 'tbx'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, format.$2),
              child: Text(format.$1),
            ),
        ],
      ),
    );
    if (extension == null) return;
    final content = encodeGlossaryFile([
      for (final entry in entries) entry.term,
    ], extension);
    await FilePicker.platform.saveFile(
      fileName: 'lingora-glossary.$extension',
      type: FileType.custom,
      allowedExtensions: [extension],
      bytes: utf8.encode(content),
    );
  });

  @override
  Widget build(BuildContext context) => LingoraBackdrop(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('术语库'),
      actions: [
        IconButton(
          tooltip: UiText.translateCurrent('导入术语'),
          onPressed: _busy ? null : _import,
          icon: const Icon(Icons.file_open_outlined),
        ),
        IconButton(
          tooltip: UiText.translateCurrent('导出术语'),
          onPressed: _busy ? null : _export,
          icon: const Icon(Icons.download_outlined),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _busy ? null : () => _edit(),
      label: const Text('添加术语'),
      icon: const Icon(Icons.add),
    ),
    body: SafeArea(
      child: FutureBuilder<List<({int id, GlossaryTerm term})>>(
        future: _entries,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Text('无法读取术语库。'));
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final entries = snapshot.data!;
          if (entries.isEmpty) return const Center(child: Text('暂无术语'));
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 88),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              final term = entry.term;
              final direction =
                  '${languageName(term.sourceLanguage, term.sourceLanguage)} → '
                  '${languageName(term.targetLanguage, term.targetLanguage)}';
              return ListTile(
                title: Text('${term.source} → ${term.target}'),
                subtitle: Text(
                  [
                    direction,
                    if (term.domain.isNotEmpty) term.domain,
                    '优先级 ${term.priority}',
                  ].join(' · '),
                ),
                onTap: _busy ? null : () => _edit(entry),
                trailing: IconButton(
                  tooltip: UiText.translateCurrent('删除术语'),
                  onPressed: _busy
                      ? null
                      : () => _delete(entry.id, term.source),
                  icon: const Icon(Icons.delete_outline),
                ),
              );
            },
          );
        },
      ),
    ),
    ),
  );
}

class _TermEditor extends StatefulWidget {
  const _TermEditor({
    required this.languages,
    required this.source,
    required this.target,
    this.entry,
  });

  final Map<String, String> languages;
  final String source;
  final String target;
  final GlossaryTerm? entry;

  @override
  State<_TermEditor> createState() => _TermEditorState();
}

class _TermEditorState extends State<_TermEditor> {
  late String _targetCode = widget.target;
  late String _sourceCode = widget.languages.containsKey(widget.source)
      ? widget.source
      : widget.target != 'en' && widget.languages.containsKey('en')
      ? 'en'
      : widget.target != 'zh' && widget.languages.containsKey('zh')
      ? 'zh'
      : widget.languages.keys.firstWhere(
          (code) => code != widget.target,
          orElse: () => widget.languages.keys.first,
        );
  late String _source = widget.entry?.source ?? '';
  late String _target = widget.entry?.target ?? '';
  late String _domain = widget.entry?.domain ?? '';
  late int _priority = widget.entry?.priority ?? 0;
  String? _error;

  Future<void> _pick(bool source) async {
    final selected = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => LanguagePicker(
          title: source ? '原文语种' : '译文语种',
          languages: widget.languages,
          selected: source ? _sourceCode : _targetCode,
        ),
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (source) {
        _sourceCode = selected;
      } else {
        _targetCode = selected;
      }
    });
  }

  void _submit() {
    try {
      Navigator.pop(
        context,
        parseGlossaryTerm({
          'source': _source,
          'target': _target,
          'source_language': _sourceCode,
          'target_language': _targetCode,
          'domain': _domain,
          'priority': _priority,
        }),
      );
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isNew = widget.entry == null;

    Widget fieldLabel(String text) => Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
    );

    return LingoraBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: Text(isNew ? '添加术语' : '编辑术语')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => _pick(true),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 6,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '原文语种',
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          languageName(
                                            _sourceCode,
                                            _sourceCode,
                                          ),
                                          style: theme.textTheme.titleSmall,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: UiText.translateCurrent('交换语种'),
                                onPressed: () => setState(() {
                                  final prev = _sourceCode;
                                  _sourceCode = _targetCode;
                                  _targetCode = prev;
                                }),
                                icon: const Icon(Icons.swap_horiz),
                              ),
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => _pick(false),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 6,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          '译文语种',
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          languageName(
                                            _targetCode,
                                            _targetCode,
                                          ),
                                          style: theme.textTheme.titleSmall,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (isNew) ...[
                            const SizedBox(height: 4),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Text(
                                '默认跟随主界面当前翻译语种，点击可按需调整',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  fieldLabel('原文术语'),
                  TextFormField(
                    initialValue: _source,
                    decoration: InputDecoration(
                      hintText: '输入需要固定译法的原文词条',
                    ),
                    onChanged: (value) => _source = value,
                  ),
                  const SizedBox(height: 18),
                  fieldLabel('固定译法'),
                  TextFormField(
                    initialValue: _target,
                    decoration: InputDecoration(
                      hintText: '输入对应的目标语言译文',
                    ),
                    onChanged: (value) => _target = value,
                  ),
                  const SizedBox(height: 18),
                  fieldLabel('领域（可选）'),
                  TextFormField(
                    initialValue: _domain,
                    decoration: InputDecoration(
                      hintText: '例如：医学、工程、法律',
                    ),
                    onChanged: (value) => _domain = value,
                  ),
                  const SizedBox(height: 18),
                  fieldLabel('优先级（数字越大越优先）'),
                  DropdownButtonFormField<int>(
                    initialValue: _priority,
                    items: [
                      for (var i = 0; i <= 9; i++)
                        DropdownMenuItem(value: i, child: Text('$i')),
                    ],
                    onChanged: (value) => setState(() => _priority = value!),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(color: colors.error),
                    ),
                  ],
                  const SizedBox(height: 28),
                  SizedBox(
                    height: 50,
                    child: FilledButton(
                      onPressed: _submit,
                      child: const Text('保存术语'),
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
}
