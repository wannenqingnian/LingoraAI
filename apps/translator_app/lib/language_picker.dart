import 'package:flutter/material.dart' hide InputDecoration, Text, Tooltip;

import 'package:localization/localization.dart';
import 'package:design_system/design_system.dart';

class LanguagePicker extends StatefulWidget {
  const LanguagePicker({
    super.key,
    required this.title,
    required this.languages,
    required this.selected,
    this.pinned = const {},
    this.recent = const [],
    this.onPin,
  });

  final String title;
  final Map<String, String> languages;
  final String selected;
  final Set<String> pinned;
  final List<String> recent;
  final Future<void> Function(String, bool)? onPin;

  @override
  State<LanguagePicker> createState() => _LanguagePickerState();
}

class _LanguagePickerState extends State<LanguagePicker> {
  late final _pinned = Set<String>.of(widget.pinned);
  String _query = '';
  bool _saving = false;

  Future<void> _togglePin(String code) async {
    if (_saving) return;
    final pin = !_pinned.contains(code);
    setState(() => _saving = true);
    try {
      await widget.onPin!(code, pin);
      if (!mounted) return;
      setState(() {
        if (pin) {
          _pinned.add(code);
        } else {
          _pinned.remove(code);
        }
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法保存置顶语种。')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final matches = {
      for (final entry in widget.languages.entries)
        if ([
          entry.key,
          entry.value,
          languageName(entry.key, entry.value),
        ].any((value) => value.toLowerCase().contains(_query)))
          entry.key,
    };
    final ordered = <String>[
      for (final code in ['', 'auto'])
        if (matches.remove(code)) code,
      for (final code in _pinned)
        if (matches.remove(code)) code,
      for (final code in widget.recent)
        if (matches.remove(code)) code,
      ...matches,
    ];
    return LingoraBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: TextField(
                    decoration: InputDecoration(
                      labelText: '搜索语言名称或代码',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (value) =>
                        setState(() => _query = value.trim().toLowerCase()),
                  ),
                ),
                Expanded(
                  child: ordered.isEmpty
                      ? const Center(child: Text('找不到匹配的语言。'))
                      : ListView.builder(
                          itemCount: ordered.length,
                          itemBuilder: (context, index) =>
                              _language(ordered[index]),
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

  Widget _language(String code) {
    final original = widget.languages[code]!;
    final label = languageName(code, original);
    final pinned = _pinned.contains(code);
    final selected = widget.selected == code;
    return ListTile(
      leading: selected
          ? const Icon(Icons.check, semanticLabel: '已选')
          : widget.recent.contains(code) && !pinned
          ? const Icon(Icons.history, semanticLabel: '最近使用')
          : null,
      title: Text(label),
      subtitle: code == 'auto' || code.isEmpty
          ? null
          : Text(label == original ? code : '$original · $code'),
      selected: selected,
      onTap: () => Navigator.pop(context, code),
      trailing: widget.onPin == null || code.isEmpty || code == 'auto'
          ? null
          : IconButton(
              tooltip: pinned
                  ? UiText.translateCurrent('取消置顶$label')
                  : UiText.translateCurrent('置顶$label'),
              onPressed: _saving ? null : () => _togglePin(code),
              icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
            ),
    );
  }
}
