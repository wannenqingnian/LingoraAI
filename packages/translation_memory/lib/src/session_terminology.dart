import 'glossary.dart';

/// Tracks terminology and proper-noun translations established in earlier
/// segments of a multi-segment document so subsequent segments stay consistent.
final class SessionTerminologyTracker {
  SessionTerminologyTracker({this.maxTerms = 8});

  final int maxTerms;
  final Map<String, GlossaryTerm> _terms = {};

  /// Records glossary terms that matched a translated segment.
  void recordMatchedGlossary(List<GlossaryTerm> matched) {
    for (final term in matched) {
      final key = term.source.trim().toLowerCase();
      if (key.isEmpty) continue;
      _terms.putIfAbsent(key, () => term);
    }
    _trim();
  }

  /// Extracts high-confidence repeated entity pairs (e.g. Title-Case phrases or
  /// quoted acronyms present in source and preserved or mapped consistently)
  /// without ever overriding explicit user glossary rules.
  void recordSegmentPair({
    required String source,
    required String target,
    required String sourceLanguage,
    required String targetLanguage,
  }) {
    final trimmedTarget = target.trim();
    if (trimmedTarget.isEmpty) return;
    // Detect uppercase acronyms (e.g. "API", "GGUF", "ONNX", "NPU") that remain
    // verbatim in the translated segment so later segments keep the exact form.
    final acronymPattern = RegExp(r'\b[A-Z][A-Z0-9_-]{2,15}\b');
    for (final match in acronymPattern.allMatches(source)) {
      final token = match.group(0)!;
      if (trimmedTarget.contains(token)) {
        final key = token.toLowerCase();
        _terms.putIfAbsent(
          key,
          () => (
            source: token,
            target: token,
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            domain: 'session',
            priority: 3,
          ),
        );
      }
    }
    _trim();
  }

  /// Returns session terms relevant to [nextSegmentSource] that do not conflict
  /// with explicit [explicitGlossary] terms for that segment.
  List<GlossaryTerm> termsForSegment(
    String nextSegmentSource, {
    List<GlossaryTerm> explicitGlossary = const [],
  }) {
    if (_terms.isEmpty || nextSegmentSource.trim().isEmpty) return const [];
    final explicitKeys = {
      for (final term in explicitGlossary) term.source.trim().toLowerCase(),
    };
    final folded = nextSegmentSource.toLowerCase();
    final matched = <GlossaryTerm>[];
    for (final entry in _terms.entries) {
      if (explicitKeys.contains(entry.key)) continue;
      if (folded.contains(entry.key)) {
        matched.add(entry.value);
      }
    }
    return List.unmodifiable(matched);
  }

  List<GlossaryTerm> get recordedTerms => List.unmodifiable(_terms.values);

  void _trim() {
    while (_terms.length > maxTerms) {
      _terms.remove(_terms.keys.first);
    }
  }
}
