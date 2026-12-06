import 'package:flutter/material.dart' hide Text;

import 'package:audio_processing/audio_processing.dart';
import 'package:localization/localization.dart';

final class InterpretationCaptionList extends StatelessWidget {
  const InterpretationCaptionList({
    super.key,
    required this.captions,
    required this.clearEnabled,
    required this.onClear,
  });

  final List<InterpretationCaption> captions;
  final bool clearEnabled;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text('双语字幕', style: Theme.of(context).textTheme.titleMedium),
          ),
          TextButton(
            onPressed: clearEnabled ? onClear : null,
            child: const Text('清空字幕'),
          ),
        ],
      ),
      for (final caption in captions)
        Card(
          margin: const EdgeInsets.only(top: 8),
          child: ListTile(
            title: SelectableText(caption.source),
            subtitle: SelectableText(
              caption.translation.isEmpty ? '正在生成译文…' : caption.translation,
            ),
            trailing: Chip(label: Text(caption.confirmed ? '已确认' : '临时')),
          ),
        ),
    ],
  );
}
