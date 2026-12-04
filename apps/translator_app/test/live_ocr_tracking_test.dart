import 'package:flutter_test/flutter_test.dart';
import 'package:lingora_ai/live_ocr_tracking.dart';
import 'package:lingora_ai/ocr_service.dart';

void main() {
  test('small OCR jitter is smoothed without losing the tracked region', () {
    final previous = TrackedOcrLine(
      line: _line(
        id: 'stable-id',
        text: 'Station',
        left: 100,
        top: 200,
        right: 300,
        bottom: 230,
      ),
    );
    final current = _line(
      id: 'new-id',
      text: 'Station',
      left: 104,
      top: 203,
      right: 304,
      bottom: 233,
    );

    final tracked = trackOcrLines(
      previous: [previous],
      current: [current],
      newWeight: 0.5,
    );

    expect(tracked, hasLength(1));
    expect(tracked.single.line.id, 'stable-id');
    expect(tracked.single.line.left, inInclusiveRange(100, 104));
    expect(tracked.single.line.top, inInclusiveRange(200, 203));
    expect(tracked.single.misses, 0);
  });

  test('large camera movement follows the new position immediately', () {
    final previous = TrackedOcrLine(
      line: _line(
        id: 'stable-id',
        text: 'Exit',
        left: 0,
        top: 0,
        right: 120,
        bottom: 30,
      ),
    );
    final current = _line(
      id: 'new-id',
      text: 'Exit',
      left: 900,
      top: 600,
      right: 1020,
      bottom: 630,
    );

    final tracked = trackOcrLines(previous: [previous], current: [current]);

    expect(tracked.single.line.id, current.id);
    expect(tracked.single.line.left, current.left);
    expect(tracked.single.line.top, current.top);
  });

  test('changed OCR text at the same position stays on one track', () {
    final previous = TrackedOcrLine(
      line: _line(
        id: 'stable-id',
        text: 'Gate A1',
        left: 100,
        top: 100,
        right: 300,
        bottom: 130,
      ),
    );
    final current = _line(
      id: 'new-id',
      text: 'Gate A7',
      left: 101,
      top: 101,
      right: 301,
      bottom: 131,
    );

    final tracked = trackOcrLines(previous: [previous], current: [current]);

    expect(tracked, hasLength(1));
    expect(tracked.single.line.id, 'stable-id');
    expect(tracked.single.line.text, 'Gate A7');
  });

  test('unmatched lines persist briefly and then leave the overlay', () {
    final moving = _line(
      id: 'moving',
      text: 'Moving',
      left: 100,
      top: 100,
      right: 300,
      bottom: 130,
    );
    final disappearing = _line(
      id: 'disappearing',
      text: 'Disappearing',
      left: 500,
      top: 500,
      right: 800,
      bottom: 530,
    );
    var tracks = trackOcrLines(previous: [], current: [moving, disappearing]);

    tracks = trackOcrLines(previous: tracks, current: [moving]);
    expect(
      tracks.singleWhere((track) => track.line.id == 'disappearing').misses,
      1,
    );

    tracks = trackOcrLines(previous: tracks, current: [moving]);
    expect(
      tracks.singleWhere((track) => track.line.id == 'disappearing').misses,
      2,
    );

    tracks = trackOcrLines(previous: tracks, current: [moving]);
    expect(tracks.where((track) => track.line.id == 'disappearing'), isEmpty);
  });

  test(
    'frame signatures separate static camera frames from changed scenes',
    () {
      expect(frameSignatureDifference([10, 20, 30], [11, 19, 31]), 1);
      expect(frameSignatureIsSimilar([10, 20, 30], [11, 19, 31]), isTrue);
      expect(frameSignatureIsSimilar([10, 20, 30], [80, 20, 30]), isFalse);
    },
  );
}

OcrLine _line({
  required String id,
  required String text,
  required double left,
  required double top,
  required double right,
  required double bottom,
}) => OcrLine(
  id: id,
  text: text,
  language: 'en',
  confidence: 0.95,
  background: '#ffffff',
  points: [
    OcrPoint(left, top),
    OcrPoint(right, top),
    OcrPoint(right, bottom),
    OcrPoint(left, bottom),
  ],
  angleDegrees: 0,
  readingOrder: 0,
  paragraphIndex: 0,
  textDirection: 'ltr',
);
