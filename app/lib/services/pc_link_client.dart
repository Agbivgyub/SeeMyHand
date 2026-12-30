import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as ws_status;

enum LinkState { disconnected, connecting, connected, error }

/// Клиент WebSocket к серверу на ПК (pc_server/server.py).
class PcLinkClient {
  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _reconnectTimer;
  Timer? _pingTimer;

  LinkState state = LinkState.disconnected;
  String lastResult = '';
  void Function()? onStateChanged;

  String get stateLabel => switch (state) {
        LinkState.connected => 'Подключено',
        LinkState.connecting => 'Подключение…',
        LinkState.error => 'Ошибка / нет связи',
        LinkState.disconnected => 'Отключено',
      };

  void _setState(LinkState s) {
    state = s;
    onStateChanged?.call();
  }

  Future<void> connect(Uri uri) async {
    disconnect(autoReconnect: false);
    _lastUri = uri;
    _setState(LinkState.connecting);
    try {
      final channel = WebSocketChannel.connect(uri);
      await channel.ready.timeout(const Duration(seconds: 5));
      _channel = channel;
      _sub = channel.stream.listen(
        _onMessage,
        onError: (_) => _onClosed(),
        onDone: _onClosed,
        cancelOnError: true,
      );
      _setState(LinkState.connected);
      // keep-alive, чтобы NAT/роутер не рвал соединение
      _pingTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        try {
          channel.sink.add(jsonEncode({'type': 'ping'}));
        } catch (_) {}
      });
    } catch (_) {
      _onClosed();
    }
  }

  void _onMessage(dynamic raw) {
    try {
      final msg = jsonDecode(raw as String) as Map<String, dynamic>;
      if (msg['type'] == 'ack') {
        lastResult = '${msg['gesture']} → ${msg['result']}';
      } else if (msg['type'] == 'hello') {
        lastResult = 'Сервер: ОС ${msg['os']}';
      }
    } catch (_) {}
  }

  void _onClosed() {
    _pingTimer?.cancel();
    _pingTimer = null;
    _sub?.cancel();
    _sub = null;
    _channel = null;
    _setState(LinkState.error);
    // автопереподключение с задержкой
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 4), () {
      if (_lastUri != null) connect(_lastUri!);
    });
  }

  Uri? _lastUri;

  void sendGesture(String name, {Map<String, dynamic>? extra}) {
    final ch = _channel;
    if (ch == null || state != LinkState.connected) return;
    ch.sink.add(jsonEncode({
      'type': 'gesture',
      'name': name,
      if (extra != null) 'extra': extra,
    }));
  }

  /// Запомнить URI для автопереподключения.
  void rememberUri(Uri uri) => _lastUri = uri;

  void disconnect({bool autoReconnect = true}) {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    if (!autoReconnect) _lastUri = null;
    _sub?.cancel();
    _sub = null;
    try {
      _channel?.sink.close(ws_status.normalClosure);
    } catch (_) {}
    _channel = null;
    _setState(LinkState.disconnected);
  }
}
