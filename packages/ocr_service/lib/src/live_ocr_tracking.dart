import 'dart:math' as math;
import 'dart:ui';

import 'ocr_service.dart';

class TrackedOcrLine {
  const TrackedOcrLine({required this.line, this.misses = 0});

  final OcrLine line;
  final int misses;
}

String normalizedOcrText(String text) =>
    text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

double frameSignatureDifference(List<int> left, List<int> right) {
  if (left.isEmpty || left.length != right.length) return double.infinity;
  var total = 0;
  for (var index = 0; index < left.length; index++) {
    total += (left[index] - right[index]).abs();
  }
  return total / left.length;
}

bool frameSignatureIsSimilar(
  List<int> left,
  List<int> right, {
  double maximumDifference = 2.5,
}) => frameSignatureDifference(left, right) <= maximumDifference;

List<TrackedOcrLine> trackOcrLines({
  required List<TrackedOcrLine> previous,
  required List<OcrLine> current,
  double newWeight = 0.62,
  int maxMisses = 2,
}) {
  final candidates = <_MatchCandidate>[];
  for (
    var previousIndex = 0;
    previousIndex < previous.length;
    previousIndex++
  ) {
    for (var currentIndex = 0; currentIndex < current.length; currentIndex++) {
      final candidate = _MatchCandidate(
        previousIndex: previousIndex,
        currentIndex: currentIndex,
        score: _matchScore(previous[previousIndex].line, current[currentIndex]),
      );
      if (candidate.score >= _matchThreshold) candidates.add(candidate);
    }
  }
  candidates.sort((left, right) => right.score.compareTo(left.score));

  final matchedPrevious = <int>{};
  final matchedCurrent = <int, int>{};
  for (final candidate in candidates) {
    if (matchedPrevious.contains(candidate.previousIndex) ||
        matchedCurrent.containsKey(candidate.currentIndex)) {
      continue;
    }
    matchedPrevious.add(candidate.previousIndex);
    matchedCurrent[candidate.currentIndex] = candidate.previousIndex;
  }

  final tracked = <TrackedOcrLine>[];
  for (var currentIndex = 0; currentIndex < current.length; currentIndex++) {
    final line = current[currentIndex];
    final previousIndex = matchedCurrent[currentIndex];
    if (previousIndex == null) {
      tracked.add(TrackedOcrLine(line: line));
      continue;
    }
    tracked.add(
      TrackedOcrLine(
        line: _smoothLine(
          previous[previousIndex].line,
          line,
          newWeight: newWeight,
        ),
      ),
    );
  }

  for (
    var previousIndex = 0;
    previousIndex < previous.length;
    previousIndex++
  ) {
    if (matchedPrevious.contains(previousIndex)) continue;
    final track = previous[previousIndex];
    final misses = track.misses + 1;
    if (misses <= maxMisses) {
      tracked.add(TrackedOcrLine(line: track.line, misses: misses));
    }
  }

  tracked.sort((left, right) {
    final vertical = left.line.top.compareTo(right.line.top);
    return vertical != 0 ? vertical : left.line.left.compareTo(right.line.left);
  });
  return tracked;
}

const _matchThreshold = 0.28;

double _matchScore(OcrLine previous, OcrLine current) {
  final previousBounds = _bounds(previous);
  final currentBounds = _bounds(current);
  final overlap = _intersectionOverUnion(previousBounds, currentBounds);
  final previousText = normalizedOcrText(previous.text);
  final currentText = normalizedOcrText(current.text);
  final sameText = previousText.isNotEmpty && previousText == currentText;
  final centerDistance =
      (previousBounds.center - currentBounds.center).distance;
  final scale = math.max(
    1.0,
    math.max(previousBounds.longestSide, currentBounds.longestSide),
  );
  final proximity = 1 / (1 + centerDistance / scale);
  return (sameText ? 100 : 0) + overlap * 20 + proximity * 5;
}

Rect _bounds(OcrLine line) =>
    Rect.fromLTRB(line.left, line.top, line.right, line.bottom);

double _intersectionOverUnion(Rect left, Rect right) {
  final intersection = left.intersect(right);
  if (intersection.width <= 0 || intersection.height <= 0) return 0;
  final intersectionArea = intersection.width * intersection.height;
  final unionArea =
      left.width * left.height + right.width * right.height - intersectionArea;
  return unionArea <= 0 ? 0 : intersectionArea / unionArea;
}

OcrLine _smoothLine(
  OcrLine previous,
  OcrLine current, {
  required double newWeight,
}) {
  final previousBounds = _bounds(previous);
  final currentBounds = _bounds(current);
  final movedFar =
      (previousBounds.center - currentBounds.center).distance >
      math.max(previousBounds.longestSide, currentBounds.longestSide) * 2.5;
  if (previous.points.length != current.points.length || movedFar) {
    return current;
  }
  return OcrLine(
    id: previous.id,
    text: current.text,
    language: current.language,
    confidence: _lerp(previous.confidence, current.confidence, newWeight),
    background: current.background,
    points: [
      for (final (index, point) in current.points.indexed)
        OcrPoint(
          _lerp(previous.points[index].x, point.x, newWeight),
          _lerp(previous.points[index].y, point.y, newWeight),
        ),
    ],
    angleDegrees: _lerpAngle(
      previous.angleDegrees,
      current.angleDegrees,
      newWeight,
    ),
    readingOrder: current.readingOrder,
    paragraphIndex: current.paragraphIndex,
    textDirection: current.textDirection,
  );
}

double _lerp(double left, double right, double amount) =>
    left + (right - left) * amount;

double _lerpAngle(double left, double right, double amount) {
  final difference = (right - left + 180) % 360 - 180;
  return left + difference * amount;
}

class _MatchCandidate {
  const _MatchCandidate({
    required this.previousIndex,
    required this.currentIndex,
    required this.score,
  });

  final int previousIndex;
  final int currentIndex;
  final double score;
}
