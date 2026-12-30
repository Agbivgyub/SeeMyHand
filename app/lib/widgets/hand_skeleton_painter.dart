import 'package:flutter/material.dart';

import '../services/gesture_classifier.dart';

/// Отрисовка скелета руки поверх превью камеры.
class HandSkeletonPainter extends CustomPainter {
  final List<Point3>? landmarks;
  final bool mirror;

  static const connections = [
    [0, 1], [1, 2], [2, 3], [3, 4],        // большой
    [0, 5], [5, 6], [6, 7], [7, 8],        // указательный
    [5, 9], [9, 10], [10, 11], [11, 12],   // средний
    [9, 13], [13, 14], [14, 15], [15, 16], // кольцевой
    [13, 17], [17, 18], [18, 19], [19, 20],// мизинец
    [0, 17],                               // ладонь
  ];

  HandSkeletonPainter({this.landmarks, this.mirror = true});

  @override
  void paint(Canvas canvas, Size size) {
    final lm = landmarks;
    if (lm == null || lm.length < 21) return;

    Offset pt(int i) {
      final p = lm[i];
      final x = mirror ? (1 - p.x) : p.x;
      return Offset(x * size.width, p.y * size.height);
    }

    final line = Paint()
      ..color = const Color(0xFF7CFFB2)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final dot = Paint()..color = Colors.white;
    final tip = Paint()
      ..color = const Color(0xFFFFD54F)
      ..style = PaintingStyle.fill;

    for (final c in connections) {
      canvas.drawLine(pt(c[0]), pt(c[1]), line);
    }
    for (var i = 0; i < 21; i++) {
      final isTip = i == 4 || i == 8 || i == 12 || i == 16 || i == 20;
      canvas.drawCircle(pt(i), isTip ? 6 : 3.5, isTip ? tip : dot);
    }
  }

  @override
  bool shouldRepaint(covariant HandSkeletonPainter old) =>
      old.landmarks != landmarks || old.mirror != mirror;
}
