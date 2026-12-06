import 'package:flutter_test/flutter_test.dart';
import 'package:translation_service/translation_service.dart';

void main() {
  const detector = StatisticalLanguageDetector();

  test('detects CJK, Cyrillic, Arabic, Thai, and Hindi scripts offline', () async {
    expect((await detector.detect('你好，这是一段简体中文测试文本。'))?.language, 'zh');
    expect((await detector.detect('こんにちは、今日はいい天気ですね。'))?.language, 'ja');
    expect((await detector.detect('안녕하세요, 만나서 반갑습니다.'))?.language, 'ko');
    expect((await detector.detect('Привет, как дела сегодня?'))?.language, 'ru');
    expect((await detector.detect('مرحبا بكم في تطبيق الترجمة'))?.language, 'ar');
    expect((await detector.detect('สวัสดีครับ ยินดีต้อนรับ'))?.language, 'th');
    expect((await detector.detect('नमस्ते, आप कैसे हैं?'))?.language, 'hi');
  });

  test('distinguishes major Latin-script languages', () async {
    expect(
      (await detector.detect('Hello, this is a simple English sentence for testing.'))?.language,
      'en',
    );
    expect(
      (await detector.detect('Bonjour, merci beaucoup pour votre aide aujourd\'hui.'))?.language,
      'fr',
    );
    expect(
      (await detector.detect('Hallo, das ist ein deutscher Satz mit Grüße und Danke.'))?.language,
      'de',
    );
    expect(
      (await detector.detect('Hola, muchas gracias por venir, ¿dónde está el hotel?'))?.language,
      'es',
    );
    expect(
      (await detector.detect('Olá, muito obrigado pela atenção, você está bem?'))?.language,
      'pt',
    );
    expect(
      (await detector.detect('Xin chào, cảm ơn bạn rất nhiều vì đã giúp đỡ.'))?.language,
      'vi',
    );
  });

  test('CompositeLanguageDetector falls back cleanly when no native model exists', () async {
    final composite = CompositeLanguageDetector(
      primary: ModelBackedLanguageDetector(
        resolveModelPath: () async => null,
        invokeNative: (path, text) async => null,
      ),
    );
    final result = await composite.detect('こんにちは世界');
    expect(result?.language, 'ja');
    expect(result?.engine, 'statistical-offline');
  });
}
