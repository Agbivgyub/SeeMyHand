import 'package:flutter_test/flutter_test.dart';

import 'package:gesture_remote/services/gesture_classifier.dart';

List<Point3> hand({
  required bool thumbOut,
  required bool index,
  required bool middle,
  required bool ring,
  required bool pinky,
}) {
  // Синтетическая рука: запястье внизу, костяшки посередине.
  // Разогнутый палец — кончик далеко от запястья; согнутый — близко.
  final lm = List<Point3>.filled(21, const Point3(0.5, 0.5, 0));
  lm[0] = const Point3(0.5, 0.9, 0); // wrist
  // MCP-костяшки
  for (final (i, x) in const [(5, 0.35), (9, 0.45), (13, 0.55), (17, 0.65)]) {
    lm[i] = Point3(x.toDouble(), 0.6, 0);
    lm[i + 1] = Point3(x.toDouble(), 0.5, 0); // PIP
    lm[i + 2] = Point3(x.toDouble(), 0.45, 0); // DIP
  }
  final flags = [index, middle, ring, pinky];
  for (var f = 0; f < 4; f++) {
    final tipIdx = 8 + f * 4;
    final mcpIdx = 5 + f * 4;
    final x = lm[mcpIdx].x;
    lm[tipIdx] = flags[f] ? Point3(x, 0.15, 0) : Point3(x, 0.58, 0);
  }
  // большой палец
  lm[1] = const Point3(0.32, 0.75, 0);
  lm[2] = const Point3(0.30, 0.68, 0);
  lm[3] = thumbOut ? const Point3(0.22, 0.62, 0) : const Point3(0.38, 0.60, 0);
  lm[4] = thumbOut ? const Point3(0.12, 0.55, 0) : const Point3(0.48, 0.55, 0);
  return lm;
}

void main() {
  final c = GestureClassifier();

  test('open palm', () {
    expect(
        c.classify(hand(thumbOut: true, index: true, middle: true, ring: true, pinky: true)),
        'open_palm');
  });

  test('fist', () {
    expect(c.classify(hand(thumbOut: false, index: false, middle: false, ring: false, pinky: false)),
        'fist');
  });

  test('peace V', () {
    expect(c.classify(hand(thumbOut: false, index: true, middle: true, ring: false, pinky: false)),
        'peace');
  });

  test('point up', () {
    expect(c.classify(hand(thumbOut: false, index: true, middle: false, ring: false, pinky: false)),
        'point_up');
  });

  test('thumbs up/down', () {
    final up = c.classify(hand(thumbOut: true, index: false, middle: false, ring: false, pinky: false));
    expect(up, anyOf('thumbs_up', 'thumbs_down'));
  });
}
