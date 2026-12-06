class InterpretationCaption {
  const InterpretationCaption({
    required this.source,
    required this.translation,
    required this.confirmed,
  });

  final String source;
  final String translation;
  final bool confirmed;

  InterpretationCaption copyWith({
    String? source,
    String? translation,
    bool? confirmed,
  }) => InterpretationCaption(
    source: source ?? this.source,
    translation: translation ?? this.translation,
    confirmed: confirmed ?? this.confirmed,
  );
}

final class InterpretationSession {
  final _captions = <InterpretationCaption>[];
  int? _activeIndex;

  List<InterpretationCaption> get captions => List.unmodifiable(_captions);

  bool get hasTemporary => _activeIndex != null;

  int begin(String source) {
    final caption = InterpretationCaption(
      source: source,
      translation: '',
      confirmed: false,
    );
    _captions.add(caption);
    _activeIndex = _captions.length - 1;
    return _activeIndex!;
  }

  void updateSource(int index, String source) {
    _requireTemporary(index);
    _captions[index] = _captions[index].copyWith(source: source);
  }

  void appendTranslation(int index, String chunk) {
    _requireTemporary(index);
    _captions[index] = _captions[index].copyWith(
      translation: _captions[index].translation + chunk,
    );
  }

  void confirm(int index) {
    _requireTemporary(index);
    _captions[index] = _captions[index].copyWith(confirmed: true);
    if (_activeIndex == index) _activeIndex = null;
  }

  void discard(int index) {
    _requireTemporary(index);
    _captions.removeAt(index);
    _activeIndex = null;
  }

  void clear() {
    _captions.clear();
    _activeIndex = null;
  }

  void _requireTemporary(int index) {
    if (index < 0 || index >= _captions.length) {
      throw RangeError.index(index, _captions, 'index');
    }
    if (_captions[index].confirmed) {
      throw StateError('已确认字幕不能再修改。');
    }
  }
}
