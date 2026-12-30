import 'dart:math' as math;

/// 21 точка скелета кисти (MediaPipe Hand Landmarker).
class HandLandmarks {
  static const wrist = 0;
  static const thumbCmc = 1, thumbMcp = 2, thumbIp = 3, thumbTip = 4;
  static const indexMcp = 5, indexPip = 6, indexDip = 7, indexTip = 8;
  static const middleMcp = 9, middlePip = 10, middleDip = 11, middleTip = 12;
  static const ringMcp = 13, ringPip = 14, ringDip = 15, ringTip = 16;
  static const pinkyMcp = 17, pinkyPip = 18, pinkyDip = 19, pinkyTip = 20;

  static const fingerTips = [thumbTip, indexTip, middleTip, ringTip, pinkyTip];
  static const fingerPips = [thumbIp, indexPip, middlePip, ringPip, pinkyPip];
  static const fingerMcps = [thumbMcp, indexMcp, middleMcp, ringMcp, pinkyMcp];
}

class Point3 {
  final double x, y, z;
  const Point3(this.x, this.y, this.z);

  double distanceTo(Point3 o) => math.sqrt(
      (x - o.x) * (x - o.x) + (y - o.y) * (y - o.y) + (z - o.z) * (z - o.z));
}

/// Эвристический классификатор жестов по точкам MediaPipe.
/// landmarks — нормализованные координаты [0..1], y растёт вниз.
class GestureClassifier {
  /// Возвращает id жеста или null.
  String? classify(List<Point3> lm) {
    if (lm.length < 21) return null;

    final palmSize = lm[HandLandmarks.wrist].distanceTo(lm[HandLandmarks.middleMcp]);
    if (palmSize < 0.02) return null; // рука слишком далеко / шум

    final extended = List<bool>.generate(5, (i) => _isFingerExtended(lm, i, palmSize));
    final curl = List<double>.generate(5, (i) => _fingerCurl(lm, i, palmSize));

    final nExt = extended.where((e) => e).length;
    final indexUp = extended[1];
    final middleUp = extended[2];
    final ringUp = extended[3];
    final pinkyUp = extended[4];
    final thumbOut = _thumbIsOut(lm, palmSize);

    // 🖐 Ладонь: все 4 + оттопыренный большой палец
    if (nExt == 4 && thumbOut &&
        curl.sublist(1).every((c) => c > 0.85)) {
      return 'open_palm';
    }

    // ✊ Кулак: ничего не разогнуто, большой прижат
    if (nExt == 0 && !thumbOut) return 'fist';

    // 👍 / 👎 Большой палец вверх/вниз, остальные в кулаке
    if (thumbOut && nExt == 0) {
      final tip = lm[HandLandmarks.thumbTip];
      final base = lm[HandLandmarks.thumbMcp];
      final dx = (tip.x - base.x).abs();
      final dy = tip.y - base.y;
      if (dy.abs() > math.max(0.06, palmSize * 0.6)) {
        // ориентация ладони неизвестна → берём вертикаль экрана
        return dy < 0 ? 'thumbs_up' : 'thumbs_down';
      }
      if (dx > palmSize) return 'thumbs_up';
    }

    // ✌️ Виктория: указательный + средний, кольцевой + мизинец согнуты
    if (indexUp && middleUp && !ringUp && !pinkyUp) return 'peace';

    // ☝️ Один указательный
    if (indexUp && !middleUp && !ringUp && !pinkyUp && !thumbOut) return 'point_up';

    // 🤟 Четыре пальца без большого
    if (nExt == 4 && !thumbOut) return 'four';

    // 👌 OK: кольцо из большого+указательного, остальные расправлены
    final gap = lm[HandLandmarks.thumbTip].distanceTo(lm[HandLandmarks.indexTip]);
    if (gap < palmSize * 0.35 && !indexUp && middleUp && ringUp && pinkyUp) {
      return 'ok';
    }

    return null;
  }

  /// Палец разогнут, если кончик заметно дальше запястья, чем второй сустав.
  bool _isFingerExtended(List<Point3> lm, int finger, double palmSize) {
    if (finger == 0) return _thumbIsOut(lm, palmSize);
    final wrist = lm[HandLandmarks.wrist];
    final tip = lm[HandLandmarks.fingerTips[finger]];
    final pip = lm[HandLandmarks.fingerPips[finger]];
    return tip.distanceTo(wrist) > pip.distanceTo(wrist) * 1.12;
  }

  /// "Расправленность" пальца 0..1 для проверки полностью открытой ладони.
  double _fingerCurl(List<Point3> lm, int finger, double palmSize) {
    if (finger == 0) return _thumbIsOut(lm, palmSize) ? 1 : 0;
    final mcp = lm[HandLandmarks.fingerMcps[finger]];
    final pip = lm[HandLandmarks.fingerPips[finger]];
    final tip = lm[HandLandmarks.fingerTips[finger]];
    final straight = mcp.distanceTo(tip);
    final bent = mcp.distanceTo(pip) + pip.distanceTo(tip);
    if (bent <= 0) return 0;
    return (straight / bent).clamp(0.0, 1.0);
  }

  /// Большой палец оттопырен, если кончик далеко от костяшки мизинца
  /// (эта точка — стабильный "противоположный край" ладони).
  bool _thumbIsOut(List<Point3> lm, double palmSize) {
    final tip = lm[HandLandmarks.thumbTip];
    final pinkyMcp = lm[HandLandmarks.pinkyMcp];
    final indexMcp = lm[HandLandmarks.indexMcp];
    final pinkyDist = tip.distanceTo(pinkyMcp);
    final indexDist = tip.distanceTo(indexMcp);
    // большой палец должен быть заметно дальше края ладони
    return pinkyDist > palmSize * 1.15 ||
        (indexDist > palmSize * 1.3 && pinkyDist > palmSize);
  }
}
