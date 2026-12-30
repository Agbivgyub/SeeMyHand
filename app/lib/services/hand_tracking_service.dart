import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:google_mediapipe/google_mediapipe.dart';

import 'gesture_classifier.dart';

/// Обёртка над MediaPipe HandLandmarker (пакет google_mediapipe).
///
/// Подаём кадры из камеры, получаем 21 точку кисти, отдаём наверх
/// распознанный жест и сырые landmarks (для отрисовки скелета).
class HandTrackingService extends ChangeNotifier {
  final GestureClassifier _classifier = GestureClassifier();

  GoogleMediaPipe? _mediapipe;
  HandLandmarker? _landmarker;
  bool get isReady => _landmarker != null;

  String? currentGesture;
  List<Point3>? lastLandmarks;
  double fps = 0;

  DateTime? _lastEmit;
  int _frameCount = 0;
  Stopwatch? _fpsWatch;

  /// Инициализация. [modelAsset] — путь к assets/hand_landmarker.task
  /// (скачать: https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/latest/hand_landmarker.task)
  Future<void> init({String modelAsset = 'assets/hand_landmarker.task'}) async {
    if (_landmarker != null) return;
    try {
      _mediapipe ??= GMPFactory.instance.createGoogleMediaPipe();
      await _mediapipe!.initialize();
      await _mediapipe!.loadTask(modelAsset);
      _landmarker = _mediapipe!.handLandmarker;
      _fpsWatch = Stopwatch()..start();
    } catch (e) {
      // В тестовой среде / без модели — тихо деградируем:
      // приложение останется работоспособным, жесты можно слать кнопками.
      debugPrint('HandTrackingService.init failed: $e');
      _landmarker = null;
    }
    notifyListeners();
  }

  /// Обработка одного кадра. Вызывать из цикла камеры (IMAGE/VIDEO режим).
  Future<void> processFrame(GMPImage image) async {
    final lm = _landmarker;
    if (lm == null) return;
    try {
      final result = await lm.detect(image);
      if (result == null || result.isEmpty || result.landmarks.isEmpty) {
        lastLandmarks = null;
        _maybeClearGesture();
        return;
      }
      final raw = result.landmarks.first;
      final points = raw
          .map((p) => Point3(p.x.toDouble(), p.y.toDouble(), p.z.toDouble()))
          .toList(growable: false);
      lastLandmarks = points;
      _countFrame();
      notifyListeners();
    } catch (e) {
      debugPrint('processFrame error: $e');
    }
  }

  void _maybeClearGesture() {
    if (currentGesture != null &&
        _lastEmit != null &&
        DateTime.now().difference(_lastEmit!) > const Duration(milliseconds: 800)) {
      currentGesture = null;
      notifyListeners();
    }
  }

  /// Стабилизация: жест должен держаться N кадров подряд, затем cooldown.
  /// Возвращает id жеста, если его пора отправить, иначе null.
  String? stabilize(String? gestureId,
      {required int holdFrames, required int cooldownMs}) {
    if (gestureId == null) return null;
    final now = DateTime.now();
    final sameAsLast = gestureId == currentGesture;
    if (!sameAsLast) {
      _holdCounter = 0;
      currentGesture = gestureId;
      _lastEmit = now; // старт удержания
      return null;
    }
    _holdCounter++;
    if (_holdCounter < holdFrames) return null;
    if (_lastSent != null &&
        now.difference(_lastSent!).inMilliseconds < cooldownMs) {
      return null;
    }
    _lastSent = now;
    _holdCounter = 0;
    return gestureId;
  }

  int _holdCounter = 0;
  DateTime? _lastSent;

  void _countFrame() {
    _frameCount++;
    final w = _fpsWatch;
    if (w != null && w.elapsedMilliseconds > 1000) {
      fps = _frameCount * 1000 / w.elapsedMilliseconds;
      _frameCount = 0;
      w.reset();
    }
  }

  /// Угол в плоскости экрана между тремя точками (для отладки эвристик).
  static double angleXY(Point3 a, Point3 b, Point3 c) {
    final v1x = a.x - b.x, v1y = a.y - b.y;
    final v2x = c.x - b.x, v2y = c.y - b.y;
    final dot = v1x * v2x + v1y * v2y;
    final m = math.sqrt(v1x * v1x + v1y * v1y) * math.sqrt(v2x * v2x + v2y * v2y);
    if (m == 0) return 0;
    return math.acos((dot / m).clamp(-1.0, 1.0));
  }

  @override
  void dispose() {
    _landmarker?.close();
    _mediapipe?.close();
    super.dispose();
  }
}
