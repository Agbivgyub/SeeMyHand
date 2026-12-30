import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/pc_link_client.dart';
import '../services/settings_service.dart';

/// Настройки подключения к серверу на ПК.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _host;
  late final TextEditingController _port;
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    final s = context.read<SettingsService>();
    _host = TextEditingController(text: s.host);
    _port = TextEditingController(text: '${s.port}');
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsService>();
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки ПК-сервера')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _host,
              decoration: const InputDecoration(
                labelText: 'IP-адрес компьютера',
                hintText: 'например 192.168.1.42',
                border: OutlineInputBorder(),
                helperText:
                    'Телефон и ПК должны быть в одной Wi-Fi сети. '
                    'IP на Windows: ipconfig, на Linux/macOS: hostname -I / ifconfig',
              ),
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _port,
              decoration: const InputDecoration(
                labelText: 'Порт WebSocket',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.number,
              validator: (v) =>
                  int.tryParse(v ?? '') == null ? 'Число' : null,
            ),
            const SizedBox(height: 24),
            Text('Задержка между командами: ${s.cooldownMs} мс'),
            Slider(
              value: s.cooldownMs.toDouble(),
              min: 300,
              max: 3000,
              divisions: 27,
              onChanged: (v) => s.save(cooldownMs: v.round()),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: const Icon(Icons.save),
              label: const Text('Сохранить и подключиться'),
              onPressed: () async {
                if (!(_formKey.currentState?.validate() ?? false)) return;
                await s.save(
                  host: _host.text,
                  port: int.parse(_port.text),
                );
                if (context.mounted) Navigator.pop(context);
              },
            ),
            const SizedBox(height: 24),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Как запустить сервер на ПК',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    SizedBox(height: 8),
                    Text('1. pip install websockets\n'
                        '2. python pc_server/server.py\n'
                        '3. Ввести IP этого компьютера сюда.\n\n'
                        'Для MyMusic:\n'
                        '• Linux: сервер сам найдёт MyMusic через playerctl/MPRIS\n'
                        '• Windows: задайте MYMUSIC_URL и MYMUSIC_TOKEN — '
                        'или оставьте системные медиа-клавиши, MyMusic их слушает.'),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
