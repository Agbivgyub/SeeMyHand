/// Описание поддерживаемых жестов и их маппинг на команды MyMusic / ПК.
library;

class GestureInfo {
  final String id;
  final String emoji;
  final String name;
  final String command;
  final String hint;

  const GestureInfo(this.id, this.emoji, this.name, this.command, this.hint);
}

const gestures = <GestureInfo>[
  GestureInfo('open_palm', '🖐', 'Ладонь', 'Play / Pause', 'Все пальцы расправлены'),
  GestureInfo('fist', '✊', 'Кулак', 'Stop', 'Все пальцы согнуты'),
  GestureInfo('thumbs_up', '👍', 'Большой палец вверх', 'Like трека', 'Один большой палец вверх'),
  GestureInfo('thumbs_down', '👎', 'Большой палец вниз', 'Dislike трека', 'Один большой палец вниз'),
  GestureInfo('peace', '✌️', 'Виктория (V)', 'Следующий трек', 'Указательный + средний'),
  GestureInfo('ok', '👌', 'OK', 'Предыдущий трек', 'Большой + указательный кольцом'),
  GestureInfo('point_up', '☝️', 'Палец вверх', 'Громкость +', 'Только указательный вверх'),
  GestureInfo('four', '🤟', 'Четыре пальца', 'Mute', 'Все кроме большого'),
];

/// Все идентификаторы жестов (для конфигурации сервера).
const gestureIds = gestures.map((g) => g.id).toList();
