import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/language_picker.dart';

void main() {
  testWidgets('shows pins and recents, searches names and exact model codes', (
    tester,
  ) async {
    final pins = <(String, bool)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: LanguagePicker(
          title: '选择译文语言',
          languages: const {
            'zh': 'Chinese',
            'zh-TR': 'Traditional Chinese',
            'ja': 'Japanese',
            'en': 'English',
          },
          selected: 'zh',
          pinned: const {'en'},
          recent: const ['ja', 'en'],
          onPin: (code, pinned) async => pins.add((code, pinned)),
        ),
      ),
    );
    expect(
      tester.getTopLeft(find.text('英语')).dy,
      lessThan(tester.getTopLeft(find.text('日语')).dy),
    );
    expect(find.text('英语'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '繁体');
    await tester.pumpAndSettle();
    expect(find.text('繁体中文'), findsOneWidget);
    expect(find.text('简体中文'), findsNothing);
    await tester.tap(find.byTooltip('置顶繁体中文'));
    await tester.pumpAndSettle();
    expect(pins, [('zh-TR', true)]);
    expect(find.byTooltip('取消置顶繁体中文'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'ZH-tr');
    await tester.pumpAndSettle();
    expect(find.text('繁体中文'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Japanese');
    await tester.pumpAndSettle();
    expect(find.text('日语'), findsOneWidget);
  });
}
