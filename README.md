# Gesture Remote (тестовая версия)

Управление музыкой на **ПК** жестами руки через камеру **телефона**.
Ориентировано на плеер [MyMusic](https://github.com/Agbivgyub/mymusic),
но работает с любым плеером, слушающим системные медиа-клавиши / MPRIS.

```
┌─────────────┐   Wi-Fi (WebSocket, JSON)   ┌──────────────┐   MPRIS / media keys /   ┌─────────┐
│  Телефон    │ ──────────────────────────▶ │  Сервер на ПК │ ─── MyMusic REST API ──▶ │ MyMusic │
│ Flutter +   │   жесты: open_palm, peace…  │  Python       │                          │  / ЛЮБОЙ│
│ MediaPipe   │ ◀────────────────────────── │               │ ◀── статус трека (TODO)  │ ПЛЕЕР   │
└─────────────┘          ack                └──────────────┘                          └─────────┘
```

## Жесты

| Жест | Команда |
|---|---|
| 🖐 Раскрытая ладонь | Play / Pause |
| ✊ Кулак | Stop |
| ✌️ Виктория | Следующий трек |
| 👌 OK | Предыдущий трек |
| 👍 Большой вверх | Like (зарезервировано под MyMusic) |
| 👎 Большой вниз | Dislike |
| ☝️ Указательный вверх | Громкость + |
| 🤟 Четыре пальца | Mute |
| Проведение рукой вправо/влево | Next / Prev (continuous, TODO в v0.2) |

Все жесты также можно слать кнопками внизу экрана — удобно для отладки без камеры.

## Структура

* `pc_server/server.py` — сервер для ПК (Windows/Linux/macOS).
* `pc_server/test_client.py` — клиент без камеры, для проверки связки.
* `app/` — Flutter-приложение (Android/iOS):
  * `lib/services/hand_tracking_service.dart` — MediaPipe Hand Landmarker (`google_mediapipe`)
  * `lib/services/gesture_classifier.dart` — эвристическая классификация по 21 точке
  * `lib/services/pc_link_client.dart` — WebSocket-клиент с автопереподключением
  * `lib/screens/home_screen.dart` — превью камеры + скелет руки + отправка жестов
  * `lib/screens/settings_screen.dart` — IP/порт ПК, задержка между командами

## Быстрый старт

### 1. Сервер на ПК

```bash
cd pc_server
pip install -r requirements.txt
python server.py                 # ws://0.0.0.0:8765
```

Проверить без телефона:

```bash
python test_client.py localhost open_palm peace thumbs_up
```

Интеграция с MyMusic:
* **Linux**: установите `playerctl` — сервер сам найдёт MyMusic через MPRIS
  (`playerctl -p MyMusic next`).
* **Windows / прямой API**: запустите MyMusic с включённым Web-API и задайте:
  ```bash
  export MYMUSIC_URL=http://127.0.0.1:37539   # порт из настроек MyMusic
  export MYMUSIC_TOKEN=<токен из настроек MyMusic>
  python server.py
  ```
  Тогда play/pause/next/prev уходят напрямую в плеер (как из самого приложения).
* Без настроек работают системные медиа-клавиши — MyMusic их тоже перехватывает.

### 2. Приложение на телефон

```bash
cd app
flutter create --platforms=android,ios .   # достроит нативные папки
# скачайте модель MediaPipe:
curl -L -o assets/hand_landmarker.task \
  "https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/latest/hand_landmarker.task"
flutter pub get
flutter run
```

В приложении: ⚙️ → введите **IP компьютера** (тот же сегмент Wi-Fi) → сохраните.
Разрешите камеру. Показывайте жесты; вибрация = команда отправлена.

Тесты классификатора: `flutter test`.

## Известные ограничения тестовой версии

* Классификатор жестов — эвристический (по геометрии пальцев); точность ~хорошая
  при фронтальной камере и хорошем свете. В v0.2 планируется CNN-головка поверх landmarks.
* `GMPImage.fromPlane(...)` может потребовать правки под конкретную версию
  `google_mediapipe` (формат кадра YUV420 → grayscale plane). Логику легко
  заменить на `detectLiveStream` из пакета.
* Нет обратной связи о текущем треке (в v0.2: сервер будет слать metadata
  MyMusic, приложение покажет обложку/название — по образцу UI MyMusic).
* iOS: добавьте `NSCameraUsageDescription` в Info.plist.
* Windows-серверу нужен открытый порт 8765 в брандмауэре.

## Roadmap

- [ ] Отображение текущего трека/обложки с ПК (WebSocket events)
- [ ] Непрерывные жесты: свайпы для громкости/перемотки
- [ ] Кастомизация маппинга жест → команда
- [ ] ML-классификатор жестов (Training Pipeline MediaPipe)
- [ ] Автообнаружение сервера в сети (mDNS)
