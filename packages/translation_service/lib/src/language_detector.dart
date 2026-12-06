import 'dart:async';
import 'dart:io';

typedef LanguageDetectionResult = ({
  String language,
  double confidence,
  String engine,
});

/// Unified interface for offline text language identification.
abstract interface class LanguageDetector {
  Future<LanguageDetectionResult?> detect(
    String text, {
    Set<String>? supportedLanguages,
  });
}

/// Optional native/ONNX/fastText model-backed detector invoked when an offline
/// `ModelKind.languageDetection` artifact is installed on device.
typedef NativeLanguageDetectCallback =
    Future<LanguageDetectionResult?> Function(String modelPath, String text);

final class ModelBackedLanguageDetector implements LanguageDetector {
  const ModelBackedLanguageDetector({
    required this.resolveModelPath,
    required this.invokeNative,
  });

  final Future<String?> Function() resolveModelPath;
  final NativeLanguageDetectCallback invokeNative;

  @override
  Future<LanguageDetectionResult?> detect(
    String text, {
    Set<String>? supportedLanguages,
  }) async {
    final modelPath = await resolveModelPath();
    if (modelPath == null || modelPath.isEmpty || !await File(modelPath).exists()) {
      return null;
    }
    try {
      final result = await invokeNative(modelPath, text);
      if (result == null) return null;
      if (supportedLanguages != null &&
          !supportedLanguages.contains(result.language)) {
        return null;
      }
      return result;
    } catch (_) {
      return null;
    }
  }
}

/// Composite detector: uses an installed high-accuracy model detector when
/// available and confident, otherwise falls back instantly to the built-in
/// zero-dependency statistical detector.
final class CompositeLanguageDetector implements LanguageDetector {
  const CompositeLanguageDetector({
    this.primary,
    this.fallback = const StatisticalLanguageDetector(),
    this.primaryMinConfidence = 0.55,
  });

  final LanguageDetector? primary;
  final LanguageDetector fallback;
  final double primaryMinConfidence;

  @override
  Future<LanguageDetectionResult?> detect(
    String text, {
    Set<String>? supportedLanguages,
  }) async {
    if (text.trim().isEmpty) return null;
    final modelResult = await primary?.detect(
      text,
      supportedLanguages: supportedLanguages,
    );
    if (modelResult != null && modelResult.confidence >= primaryMinConfidence) {
      return modelResult;
    }
    return fallback.detect(text, supportedLanguages: supportedLanguages);
  }
}

/// Instant, zero-dependency offline language detector combining Unicode script
/// distribution with Latin-script stopword & character trigram scoring.
final class StatisticalLanguageDetector implements LanguageDetector {
  const StatisticalLanguageDetector();

  static const _traditionalChars =
      '體國學語譯書點開關機電網車馬長門風雲龍鳳萬億與為這說時會來過經還進對實發無從當後動種頭問見現裡邊應樣給讓把被於將與並則卻雖仍僅已將';
  static const _simplifiedChars =
      '体国学语译书点开关机电车马长门风云龙凤万亿与为这说时会来过经还进对实发无从当后动种头问见现里边应样给让把被于将并则却虽仍仅已';

  static const Map<String, Set<String>> _latinStopwords = {
    'en': {
      'the', 'and', 'is', 'are', 'was', 'were', 'have', 'has', 'with', 'this',
      'that', 'from', 'for', 'not', 'you', 'your', 'will', 'would', 'about',
      'which', 'their', 'there', 'what', 'when', 'hello', 'please', 'thank',
    },
    'fr': {
      'le', 'la', 'les', 'des', 'une', 'est', 'sont', 'dans', 'pour', 'avec',
      'pas', 'plus', 'vous', 'nous', 'mais', 'comme', 'tout', 'fait', 'bonjour',
      'merci', 'être', 'avoir', 'cette', 'aussi',
    },
    'de': {
      'der', 'die', 'das', 'und', 'ist', 'sind', 'nicht', 'mit', 'ein', 'eine',
      'für', 'auf', 'dem', 'den', 'von', 'sich', 'auch', 'als', 'noch', 'nach',
      'wird', 'haben', 'hallo', 'danke', 'bitte', 'über',
    },
    'es': {
      'el', 'la', 'los', 'las', 'una', 'unos', 'que', 'por', 'para', 'con',
      'como', 'pero', 'más', 'este', 'esta', 'todo', 'hola', 'gracias', 'donde',
      'cuando', 'porque', 'también', 'muy', 'está',
    },
    'pt': {
      'que', 'não', 'com', 'uma', 'para', 'por', 'mais', 'como', 'mas', 'foi',
      'ser', 'tem', 'são', 'está', 'isso', 'este', 'esta', 'olá', 'obrigado',
      'você', 'também', 'muito', 'pelo', 'pela',
    },
    'it': {
      'che', 'non', 'per', 'con', 'una', 'sono', 'della', 'delle', 'degli',
      'anche', 'come', 'più', 'questo', 'questa', 'ciao', 'grazie', 'molto',
      'tutto', 'dove', 'quando', 'perché',
    },
    'nl': {
      'het', 'een', 'van', 'dat', 'niet', 'met', 'voor', 'zijn', 'maar', 'ook',
      'naar', 'uit', 'nog', 'wel', 'geen', 'deze', 'waar', 'hallo', 'dank',
    },
    'tr': {
      'bir', 've', 'bu', 'için', 'ile', 'olarak', 'daha', 'çok', 'ama', 'gibi',
      'merhaba', 'teşekkür', 'olan', 'kadar', 'sonra', 'değil',
    },
    'vi': {
      'của', 'và', 'là', 'có', 'trong', 'cho', 'không', 'được', 'với', 'một',
      'các', 'những', 'này', 'người', 'xin', 'chào', 'cảm', 'ơn',
    },
    'id': {
      'yang', 'dan', 'di', 'ini', 'itu', 'dengan', 'untuk', 'tidak', 'dari',
      'pada', 'dalam', 'adalah', 'akan', 'juga', 'terima', 'kasih', 'halo',
    },
    'pl': {
      'nie', 'jest', 'się', 'jak', 'ale', 'czy', 'przez', 'dla', 'oraz',
      'tylko', 'może', 'bardzo', 'dzień', 'dobry', 'dziękuję',
    },
  };

  static const Map<String, List<String>> _latinTrigrams = {
    'en': ['the', 'and', 'ing', 'ion', 'tio', 'ent', 'for', 'tha', 'hat'],
    'fr': ['les', 'ent', 'ion', 'que', 'ait', 'est', 'our', 'ant', 'ous'],
    'de': ['der', 'ein', 'ich', 'sch', 'cht', 'den', 'die', 'ung', 'und'],
    'es': ['que', 'ent', 'ion', 'los', 'las', 'est', 'ado', 'par', 'con'],
    'pt': ['que', 'ent', 'ção', 'com', 'est', 'dos', 'par', 'ado', 'nha'],
    'it': ['che', 'ion', 'ent', 'per', 'ell', 'ato', 'con', 'sta', 'gli'],
    'nl': ['een', 'van', 'het', 'ver', 'aar', 'den', 'ing', 'oor', 'iet'],
    'tr': ['lar', 'ler', 'bir', 'ini', 'yor', 'eri', 'ind', 'ara', 'mak'],
    'vi': ['ông', 'ngư', 'hôn', 'ược', 'nhữ', 'của', 'tro', 'một', 'không'],
    'id': ['ang', 'kan', 'yan', 'ber', 'men', 'dan', 'ter', 'per', 'ala'],
    'pl': ['nie', 'prz', 'rze', 'czn', 'ści', 'owa', 'eni', 'jest', 'dzi'],
  };

  @override
  Future<LanguageDetectionResult?> detect(
    String text, {
    Set<String>? supportedLanguages,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    var han = 0;
    var hiraganaKatakana = 0;
    var hangul = 0;
    var latin = 0;
    var cyrillic = 0;
    var ukrainianHint = 0;
    var arabic = 0;
    var persianHint = 0;
    var urduHint = 0;
    var devanagari = 0;
    var thai = 0;
    var greek = 0;
    var hebrew = 0;
    var tibetan = 0;
    var myanmar = 0;
    var khmer = 0;
    var vietnameseDiacritics = 0;

    var tradHits = 0;
    var simpHits = 0;

    for (final rune in trimmed.runes) {
      if ((rune >= 0x4E00 && rune <= 0x9FFF) ||
          (rune >= 0x3400 && rune <= 0x4DBF)) {
        han++;
        final ch = String.fromCharCode(rune);
        if (_traditionalChars.contains(ch)) tradHits++;
        if (_simplifiedChars.contains(ch)) simpHits++;
      } else if ((rune >= 0x3040 && rune <= 0x309F) ||
          (rune >= 0x30A0 && rune <= 0x30FF)) {
        hiraganaKatakana++;
      } else if ((rune >= 0xAC00 && rune <= 0xD7AF) ||
          (rune >= 0x1100 && rune <= 0x11FF)) {
        hangul++;
      } else if ((rune >= 0x0041 && rune <= 0x005A) ||
          (rune >= 0x0061 && rune <= 0x007A) ||
          (rune >= 0x00C0 && rune <= 0x024F) ||
          (rune >= 0x1E00 && rune <= 0x1EFF)) {
        latin++;
        if (rune >= 0x1EA0 && rune <= 0x1EF9 ||
            rune == 0x0110 ||
            rune == 0x0111 ||
            rune == 0x01A0 ||
            rune == 0x01A1 ||
            rune == 0x01AF ||
            rune == 0x01B0) {
          vietnameseDiacritics++;
        }
      } else if (rune >= 0x0400 && rune <= 0x04FF) {
        cyrillic++;
        if (rune == 0x0404 ||
            rune == 0x0454 ||
            rune == 0x0406 ||
            rune == 0x0456 ||
            rune == 0x0407 ||
            rune == 0x0457 ||
            rune == 0x0490 ||
            rune == 0x0491) {
          ukrainianHint++;
        }
      } else if (rune >= 0x0600 && rune <= 0x06FF) {
        arabic++;
        if (rune == 0x067E ||
            rune == 0x0686 ||
            rune == 0x0698 ||
            rune == 0x06AF ||
            rune == 0x06CC) {
          persianHint++;
        }
        if (rune == 0x0679 ||
            rune == 0x0688 ||
            rune == 0x0691 ||
            rune == 0x06BA ||
            rune == 0x06C1 ||
            rune == 0x06D2) {
          urduHint++;
        }
      } else if (rune >= 0x0900 && rune <= 0x097F) {
        devanagari++;
      } else if (rune >= 0x0E00 && rune <= 0x0E7F) {
        thai++;
      } else if (rune >= 0x0370 && rune <= 0x03FF) {
        greek++;
      } else if (rune >= 0x0590 && rune <= 0x05FF) {
        hebrew++;
      } else if (rune >= 0x0F00 && rune <= 0x0FFF) {
        tibetan++;
      } else if (rune >= 0x1000 && rune <= 0x109F) {
        myanmar++;
      } else if (rune >= 0x1780 && rune <= 0x17FF) {
        khmer++;
      }
    }

    final totalLetters =
        han +
        hiraganaKatakana +
        hangul +
        latin +
        cyrillic +
        arabic +
        devanagari +
        thai +
        greek +
        hebrew +
        tibetan +
        myanmar +
        khmer;
    if (totalLetters == 0) return null;

    LanguageDetectionResult? pick(String lang, double confidence) {
      if (supportedLanguages != null && !supportedLanguages.contains(lang)) {
        return null;
      }
      return (
        language: lang,
        confidence: confidence.clamp(0.0, 1.0),
        engine: 'statistical-offline',
      );
    }

    // Non-Latin scripts have very high precision from Unicode block distribution.
    if (hiraganaKatakana > 0 && (hiraganaKatakana + han) >= latin) {
      return pick('ja', 0.96);
    }
    if (hangul > 0 && hangul >= latin && hangul >= han) {
      return pick('ko', 0.96);
    }
    if (han > 0 && han >= latin) {
      if (tradHits > simpHits && tradHits >= 2) {
        return pick('zh-TR', 0.88) ?? pick('zh', 0.92);
      }
      return pick('zh', 0.94);
    }
    if (cyrillic >= latin && cyrillic > 0) {
      if (ukrainianHint > 0) {
        return pick('uk', 0.90) ?? pick('ru', 0.85);
      }
      return pick('ru', 0.92);
    }
    if (arabic >= latin && arabic > 0) {
      if (urduHint > 0) return pick('ur', 0.88) ?? pick('ar', 0.82);
      if (persianHint > 0) return pick('fa', 0.88) ?? pick('ar', 0.82);
      return pick('ar', 0.92);
    }
    if (thai > 0 && thai >= latin) return pick('th', 0.95);
    if (devanagari > 0 && devanagari >= latin) return pick('hi', 0.90);
    if (greek > 0 && greek >= latin) return pick('el', 0.94);
    if (hebrew > 0 && hebrew >= latin) return pick('he', 0.94);
    if (tibetan > 0 && tibetan >= latin) return pick('bo', 0.95);
    if (myanmar > 0 && myanmar >= latin) return pick('my', 0.95);
    if (khmer > 0 && khmer >= latin) return pick('km', 0.95);

    // Latin-script scoring.
    if (vietnameseDiacritics >= 2) {
      return pick('vi', 0.93);
    }
    return _scoreLatin(trimmed, supportedLanguages: supportedLanguages);
  }

  LanguageDetectionResult? _scoreLatin(
    String text, {
    Set<String>? supportedLanguages,
  }) {
    final lower = text.toLowerCase();
    final words = RegExp(r"[\p{L}']+", unicode: true)
        .allMatches(lower)
        .map((m) => m.group(0)!)
        .toList();

    final scores = <String, double>{};
    for (final lang in _latinStopwords.keys) {
      if (supportedLanguages != null && !supportedLanguages.contains(lang)) {
        continue;
      }
      var score = 0.0;
      final stops = _latinStopwords[lang]!;
      for (final word in words) {
        if (stops.contains(word)) score += 3.0;
      }
      final trigrams = _latinTrigrams[lang] ?? const [];
      for (final gram in trigrams) {
        if (lower.contains(gram)) score += 1.2;
      }
      // Diacritic hints
      if (lang == 'de' && RegExp(r'[äöüß]').hasMatch(lower)) score += 3.5;
      if (lang == 'fr' && RegExp(r'[éèêëàâùûçœ]').hasMatch(lower)) score += 2.5;
      if (lang == 'es' && RegExp(r'[ñ¿¡áéíóú]').hasMatch(lower)) score += 3.0;
      if (lang == 'pt' && RegExp(r'[ãõçáéíóúâêô]').hasMatch(lower)) score += 3.5;
      if (lang == 'tr' && RegExp(r'[ğşıİçöü]').hasMatch(lower)) score += 3.5;
      if (lang == 'pl' && RegExp(r'[ąćęłńóśźż]').hasMatch(lower)) score += 4.0;
      if (score > 0) scores[lang] = score;
    }

    if (scores.isEmpty) {
      if (supportedLanguages == null || supportedLanguages.contains('en')) {
        return (
          language: 'en',
          confidence: 0.50,
          engine: 'statistical-offline',
        );
      }
      return null;
    }

    final ranked = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final best = ranked.first;
    final secondScore = ranked.length > 1 ? ranked[1].value : 0.0;
    final margin = (best.value - secondScore) / (best.value + 1.0);
    final confidence = (0.58 + margin * 0.37).clamp(0.55, 0.95);
    return (
      language: best.key,
      confidence: confidence,
      engine: 'statistical-offline',
    );
  }
}
