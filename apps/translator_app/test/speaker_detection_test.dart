import 'package:flutter_test/flutter_test.dart';
import 'package:audio_processing/audio_processing.dart';

void main() {
  test('recognizes scripts with sufficient confidence', () {
    expect(detectSpeakerLanguage('今日はいい天気です', {'ja', 'zh'}).language, 'ja');
    expect(detectSpeakerLanguage('안녕하세요', {'ko', 'en'}).language, 'ko');
    expect(detectSpeakerLanguage('مرحبا', {'ar', 'en'}).language, 'ar');
    expect(detectSpeakerLanguage('Привет', {'ru', 'en'}).language, 'ru');
  });

  test('does not force a speaker when evidence is ambiguous', () {
    final han = detectSpeakerLanguage('你好', {'zh', 'yue'});
    expect(han.language, isNull);
    expect(han.confidence, lessThan(0.6));
    final latin = detectSpeakerLanguage('table', {'en', 'fr'});
    expect(latin.language, isNull);
  });
}
