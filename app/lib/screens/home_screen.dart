import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mediapipe/google_mediapipe.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:vibration/vibration.dart';

import '../services/gesture_classifier.dart';
import '../services/gestures.dart';
import '../services/hand_tracking_service.dart';
import '../services/pc_link_client.dart';
import '../services/settings_service.dart';
import '../widgets/hand_skeleton_painter.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final PcLinkClient _link = PcLinkClient();
  final HandTrackingService _tracking = HandTrackingService();

  CameraController? _camera;
  List<Point3>? _drawLandmarks;
  String _statusText = 'Камера выключена';
  bool _running = false;
  bool _cameraError = false;

  // Стабилизация жеста: держим N кадров, затем cooldown
  static const _holdFrames = 5;
  int _lastSentMs = 0;
  String? _pendingGesture;
  int _pendingCount = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _link.onStateChanged = () => setState(() {});
    _tracking.addListener(_onTrackingUpdate);
    _connectAndStart();
  }

  Future<void> _connectAndStart() async {
    final settings = context.read<SettingsService>();
    if (settings.isConfigured) {
      await _link.connect(settings.wsUri);
    }
    await _startCamera();
  }

  Future<void> _startCamera() async {
    if (!await Permission.camera.request().isGranted) {
      setState(() => _statusText = 'Нет разрешения на камеру');
      return;
    }
    try {
      final cameras = await availableCameras();
      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await controller.initialize();
      await _tracking.init();
      if (!mounted) return;
      setState(() {
        _camera = controller;
        _cameraError = false;
      });
      await controller.startImageStream(_onFrame);
      setState(() => _running = true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cameraError = true;
        _statusText = 'Камера/модель недоступны ($e). '
            'Можно тестировать кнопки отправки ниже.';
      });
    }
  }

  DateTime _lastProcess = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _onFrame(CameraImage image) async {
    if (!_running || _camera == null) return;
    final now = DateTime.now();
    // ограничиваем частоту инференса ~15 FPS
    if (now.difference(_lastProcess).inMilliseconds < 66) return;
    _lastProcess = now;
    try {
      final gmp = GMPImage.fromPlane(image.planes[0],
          width: image.width, height: image.height);
      await _tracking.processFrame(gmp);
    } catch (_) {
      // fallback: конвертация через bitmap может отличаться по версиям пакета
    }
  }

  void _onTrackingUpdate() {
    if (!mounted) return;
    final lm = _tracking.lastLandmarks;
    setState(() => _drawLandmarks = lm);
    if (lm == null) {
      _pendingGesture = null;
      _pendingCount = 0;
      return;
    }
    final gesture = GestureClassifier().classify(lm);
    _debounce(gesture);
  }

  void _debounce(String? gesture) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (gesture == null) {
      _pendingGesture = null;
      _pendingCount = 0;
      return;
    }
    if (gesture == _pendingGesture) {
      _pendingCount++;
    } else {
      _pendingGesture = gesture;
      _pendingCount = 1;
    }
    final settings = context.read<SettingsService>();
    if (_pendingCount >= _holdFrames &&
        now - _lastSentMs > settings.cooldownMs) {
      _lastSentMs = now;
      _pendingCount = 0;
      _fire(_pendingGesture!);
    }
  }

  Future<void> _fire(String gestureId) async {
    _link.sendGesture(gestureId);
    if (await Vibration.hasVibrator() ?? false) {
      Vibration.vibrate(duration: 60);
    }
    final info = gestures.firstWhere((g) => g.id == gestureId);
    if (mounted) {
      setState(() => _statusText = '${info.emoji} ${info.command}');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(milliseconds: 900),
        content: Text('${info.emoji} $gestureId → ${info.command}'),
      ));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _running = false;
      _camera?.stopImageStream();
    } else if (state == AppLifecycleState.resumed && _camera != null) {
      _running = true;
      _camera!.startImageStream(_onFrame);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tracking.removeListener(_onTrackingUpdate);
    _tracking.dispose();
    _camera?.dispose();
    _link.disconnect(autoReconnect: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    final controller = _camera;
    final connected = _link.state == LinkState.connected;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Gesture Remote'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Center(
              child: Chip(
                avatar: Icon(
                  connected ? Icons.link : Icons.link_off,
                  color: connected ? Colors.greenAccent : Colors.redAccent,
                  size: 18,
                ),
                label: Text(_link.stateLabel,
                    style: const TextStyle(fontSize: 12)),
                onDeleted: () =>
                    Navigator.push(context,
                        MaterialPageRoute(builder: (_) => const SettingsScreen())),
                deleteIcon: const Icon(Icons.settings, size: 18),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (controller != null && controller.value.isInitialized)
                  FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: controller.value.previewSize?.height ?? 480,
                      height: controller.value.previewSize?.width ?? 640,
                      child: CameraPreview(controller),
                    ),
                  )
                else
                  Container(
                    color: Colors.black26,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_cameraError ? Icons.videocam_off : Icons.videocam,
                              size: 64, color: Colors.white38),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: Text(_statusText,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white54)),
                          ),
                        ],
                      ),
                    ),
                  ),
                CustomPaint(
                  painter: HandSkeletonPainter(landmarks: _drawLandmarks),
                ),
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _badge(_tracking.isReady
                          ? 'MediaPipe OK · ${_tracking.fps.toStringAsFixed(0)} fps'
                          : 'MediaPipe не загружен'),
                      const SizedBox(height: 6),
                      _badge('Сервер: ${settings.isConfigured ? "${settings.host}:${settings.port}" : "не задан"}'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                children: [
                  Text(_statusText,
                      style:
                          const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 92,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: gestures.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        final g = gestures[i];
                        return ActionChip(
                          avatar: Text(g.emoji, style: const TextStyle(fontSize: 20)),
                          label: Text(g.command,
                              style: const TextStyle(fontSize: 11)),
                          onPressed: () => _fire(g.id),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
        icon: const Icon(Icons.settings),
        label: const Text('ПК-сервер'),
      ),
    );
  }

  Widget _badge(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text,
            style: const TextStyle(color: Colors.white, fontSize: 12)),
      );
}
