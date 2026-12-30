import 'package:shared_preferences/shared_preferences.dart';

/// Хранение настроек подключения к серверу на ПК.
class SettingsService extends ChangeNotifier {
  static const _kHost = 'pc_host';
  static const _kPort = 'pc_port';
  static const _kCooldown = 'gesture_cooldown_ms';

  String host;
  int port;
  int cooldownMs;

  SettingsService({
    this.host = '',
    this.port = 8765,
    this.cooldownMs = 1200,
  });

  static Future<SettingsService> load() async {
    final prefs = await SharedPreferences.getInstance();
    return SettingsService(
      host: prefs.getString(_kHost) ?? '',
      port: prefs.getInt(_kPort) ?? 8765,
      cooldownMs: prefs.getInt(_kCooldown) ?? 1200,
    );
  }

  Uri get wsUri => Uri.parse('ws://$host:$port');

  bool get isConfigured => host.trim().isNotEmpty;

  Future<void> save({String? host, int? port, int? cooldownMs}) async {
    final prefs = await SharedPreferences.getInstance();
    if (host != null) this.host = host.trim();
    if (port != null) this.port = port;
    if (cooldownMs != null) this.cooldownMs = cooldownMs;
    await prefs.setString(_kHost, this.host);
    await prefs.setInt(_kPort, this.port);
    await prefs.setInt(_kCooldown, this.cooldownMs);
    notifyListeners();
  }
}
