import 'package:flutter/material.dart' hide InputDecoration, Text, Tooltip;

import 'package:app_core/app_core.dart';
import 'package:design_system/design_system.dart';
import 'package:localization/localization.dart';

class TranslationStylePage extends StatefulWidget {
  const TranslationStylePage({
    required this.initial,
    required this.onSave,
    super.key,
  });

  final TranslationPreferences initial;
  final Future<void> Function(TranslationPreferences) onSave;

  @override
  State<TranslationStylePage> createState() => _TranslationStylePageState();
}

class _TranslationStylePageState extends State<TranslationStylePage> {
  late var _preferences = widget.initial;
  late final _custom = TextEditingController(
    text: widget.initial.customInstruction,
  );
  late final _tone = TextEditingController(text: widget.initial.tone);
  late final _region = TextEditingController(text: widget.initial.region);
  late final _honorifics = TextEditingController(
    text: widget.initial.honorifics,
  );
  late final _domain = TextEditingController(text: widget.initial.domain);
  late final _audience = TextEditingController(text: widget.initial.audience);
  late final _habits = TextEditingController(
    text: widget.initial.writingHabits,
  );
  late final _banned = TextEditingController(text: widget.initial.bannedTerms);
  late final _fixed = TextEditingController(
    text: widget.initial.fixedTranslations,
  );
  var _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [
      _custom,
      _tone,
      _region,
      _honorifics,
      _domain,
      _audience,
      _habits,
      _banned,
      _fixed,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final preferences = TranslationPreferences(
      style: _preferences.style,
      tone: _tone.text,
      region: _region.text,
      honorifics: _honorifics.text,
      domain: _domain.text,
      audience: _audience.text,
      writingHabits: _habits.text,
      bannedTerms: _banned.text,
      fixedTranslations: _fixed.text,
      customInstruction: _custom.text,
    );
    if (preferences.style == TranslationStyle.custom &&
        preferences.customInstruction.trim().isEmpty) {
      setState(() => _error = '请填写自定义风格说明。');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(preferences);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() => _error = '无法保存翻译偏好。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => LingoraBackdrop(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('翻译风格')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('选择风格', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final style in TranslationStyle.values)
                ChoiceChip(
                  label: Text(style.label),
                  selected: _preferences.style == style,
                  onSelected: _saving
                      ? null
                      : (_) => setState(
                          () => _preferences = _preferences.copyWith(
                            style: style,
                          ),
                        ),
                ),
            ],
          ),
          if (_preferences.style == TranslationStyle.custom) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _custom,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: '自定义风格说明',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 24),
          Text('个性化偏好', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          _field(_tone, '表达语气', '例如：温和、直接、幽默'),
          _field(_region, '地区用语', '例如：中国大陆、英国英语'),
          _field(_honorifics, '敬语等级', '例如：正式敬语、亲近自然'),
          _field(_domain, '专业领域', '例如：医疗、法律、游戏'),
          _field(_audience, '目标受众', '例如：普通读者、技术人员'),
          _field(_habits, '表达习惯', '例如：短句、主动语态'),
          _field(_banned, '禁用词汇', '用逗号分隔需要避免的词'),
          _field(_fixed, '固定译法', '例如：Orbit → 轨道'),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(_saving ? '正在保存' : '保存偏好'),
          ),
        ],
      ),
    ),
    ),
  );

  Widget _field(TextEditingController controller, String label, String hint) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          minLines: 1,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
      );
}
