#!/usr/bin/env python3
"""
Gesture Remote — сервер для ПК.

Принимает жесты по WebSocket от мобильного приложения и выполняет
медиа-команды:
  * Windows : через API SendMediaEvent (play/pause, next, prev, stop) +
              регулятор громкости через pycaw.
  * Linux   : playerctl / MPRIS (подходит в т.ч. для MyMusic,
              который регистрирует MPRIS-интерфейс) + pactamplike/amixer.
  * macOS   : AppleScript (Keys/Media) + osascript volume.

Запуск:
    pip install -r requirements.txt
    python server.py [--port 8765]

Приложение MyMusic (https://github.com/Agbivgyub/mymusic):
  на Linux оно видно playerctl как "MyMusic" — команды уходят напрямую ему.
  На Windows можно использовать MyMusic REST API: задайте MYMUSIC_URL
  (например http://127.0.0.1:37539) и токен из настроек MyMusic,
  тогда play/pause/next/prev будут слаться в сам плеер (качество управления
  как в самом приложении). Если переменные не заданы — используются
  системные медиа-клавиши, которые MyMusic тоже перехватывает.
"""

import argparse
import asyncio
import errno
import json
import logging
import os
import platform
import subprocess
import sys
from urllib import request as urlrequest

try:
    import websockets
except ImportError:
    print("Не хватает зависимости. Установите:  pip install websockets")
    sys.exit(1)

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("gesture-server")

SYSTEM = platform.system()  # Windows / Linux / Darwin

# ---------------------------------------------------------------------------
# Мультимедийные действия
# ---------------------------------------------------------------------------

MYMUSIC_URL = os.environ.get("MYMUSIC_URL", "").rstrip("/")
MYMUSIC_TOKEN = os.environ.get("MYMUSIC_TOKEN", "")


def _run(cmd, **kw):
    log.debug("exec: %s", cmd)
    return subprocess.run(cmd, shell=isinstance(cmd, str), check=False, **kw)


# --- Windows ---------------------------------------------------------------

if SYSTEM == "Windows":
    import ctypes

    VK_MEDIA_NEXT_TRACK = 0xB0
    VK_MEDIA_PREV_TRACK = 0xB1
    VK_MEDIA_STOP = 0xB2
    VK_MEDIA_PLAY_PAUSE = 0xB3

    def _key(vk):
        user32 = ctypes.windll.user32
        KEYEVENTF_KEYUP = 0x0002
        user32.keybd_event(vk, 0, 0, 0)
        user32.keybd_event(vk, 0, KEYEVENTF_KEYUP, 0)

    def media_play_pause():
        _key(VK_MEDIA_PLAY_PAUSE)

    def media_next():
        _key(VK_MEDIA_NEXT_TRACK)

    def media_prev():
        _key(VK_MEDIA_PREV_TRACK)

    def media_stop():
        _key(VK_MEDIA_STOP)

    def set_volume(delta: float):
        """delta: -1..1 относительно текущей; используем клавиши-утилиты."""
        if abs(delta) < 0.01:
            return
        vk = 0xAF if delta > 0 else 0xAE  # Volume Up / Down
        steps = max(1, int(abs(delta) * 20))
        for _ in range(steps):
            _key(vk)

elif SYSTEM == "Linux":
    # playerctl умеет выбирать плеер: сначала пробуем MyMusic, потом активный.
    PLAYERS = ["MyMusic", "myMusic", ""]

    def _playerctl(args, player=None):
        cmd = ["playerctl"]
        if player:
            cmd += ["-p", player]
        cmd += args
        try:
            r = subprocess.run(cmd, capture_output=True, timeout=5)
            return r.returncode == 0 and (not r.stdout or b"No player" not in r.stdout)
        except FileNotFoundError:
            log.error("playerctl не найден. Установите: sudo apt install playerctl")
            return False

    def _pc(args):
        for p in PLAYERS:
            if _playerctl(args, p):
                return True
        return False

    def media_play_pause():
        _pc(["play-pause"])

    def media_next():
        _pc(["next"])

    def media_prev():
        _pc(["previous"])

    def media_stop():
        _pc(["stop"])

    def set_volume(delta: float):
        pct = f"{int(abs(delta) * 100)}%"
        sign = "+" if delta > 0 else "-"
        if _run(["pactl", "set-sink-volume", "@DEFAULT_SINK@", f"{sign}{pct}"],
                capture_output=True).returncode != 0:
            _run(["amixer", "-q", "sset", "Master", f"{int(abs(delta)*100)}%{'+' if delta>0 else '-'}"],
                 capture_output=True)

elif SYSTEM == "Darwin":
    def _osa(script):
        _run(["osascript", "-e", script], capture_output=True)

    def media_play_pause():
        _osa('tell application "System Events" to key code 164')

    def media_next():
        _osa('tell application "System Events" to key code 96')

    def media_prev():
        _osa('tell application "System Events" to key code 97')

    def media_stop():
        media_play_pause()

    def set_volume(delta: float):
        cur = subprocess.run(["osascript", "-e", "output volume of (get volume settings)"],
                             capture_output=True, text=True).stdout.strip()
        v = max(0, min(100, int(cur or 50) + int(delta * 100)))
        _osa(f'set volume {v}')

else:  # неизвестная ОС — заглушки

    def media_play_pause(): log.warning("OS не поддерживается")
    def media_next(): ...
    def media_prev(): ...
    def media_stop(): ...
    def set_volume(delta): ...


# ---------------------------------------------------------------------------
# Прямое управление MyMusic через его HTTP API (если настроено)
# ---------------------------------------------------------------------------

def mymusic_command(action: str) -> bool:
    """Отправить команду в MyMusic REST API. True — если удалось."""
    if not MYMUSIC_URL:
        return False
    routes = {
        "play_pause": "/api/v1/player/playpause",
        "next": "/api/v1/player/next",
        "previous": "/api/v1/player/previous",
        "stop": "/api/v1/player/stop",
    }
    route = routes.get(action)
    if not route:
        return False
    try:
        req = urlrequest.Request(MYMUSIC_URL + route, method="POST")
        if MYMUSIC_TOKEN:
            req.add_header("Authorization", f"Bearer {MYMUSIC_TOKEN}")
        with urlrequest.urlopen(req, timeout=3) as resp:
            return resp.status < 400
    except Exception as e:
        log.warning("MyMusic API недоступен: %s", e)
        return False


# ---------------------------------------------------------------------------
# Обработка жестов
# ---------------------------------------------------------------------------

GESTURE_MAP = {
    "open_palm":     lambda: ("play_pause", media_play_pause),
    "fist":          lambda: ("stop", media_stop),
    "thumbs_up":     lambda: ("like", None),          # лайк трека (зарезервировано)
    "thumbs_down":   lambda: ("dislike", None),
    "peace":         lambda: ("next", media_next),
    "ok":            lambda: ("previous", media_prev),
    "point_up":      lambda: ("vol+", None),
    "point_down":    lambda: ("vol-", None),
    "four":          lambda: ("mute", None),
    "call":          lambda: ("volume_mid", None),
}


def apply_volume(direction: str):
    if direction == "vol+":
        set_volume(+0.10)
    elif direction == "vol-":
        set_volume(-0.10)
    elif direction == "mute":
        if SYSTEM == "Linux":
            _run(["pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"], capture_output=True)
        elif SYSTEM == "Windows":
            _key(0xAD)  # Volume Mute
        else:
            _osa("set volume with output muted")
    elif direction == "volume_mid":
        if SYSTEM == "Linux":
            _run(["pactl", "set-sink-volume", "@DEFAULT_SINK@", "50%"], capture_output=True)


def handle_gesture(name: str, extra: dict | None = None) -> str:
    # Непрерывные жесты (проведения рукой по горизонтали/вертикали)
    if name == "swipe_right":
        media_next(); return "next (swipe)"
    if name == "swipe_left":
        media_prev(); return "previous (swipe)"
    if name == "swipe_up":
        set_volume(+0.1); return "volume up (swipe)"
    if name == "swipe_down":
        set_volume(-0.1); return "volume down (swipe)"

    entry = GESTURE_MAP.get(name)
    if not entry:
        return f"unknown gesture: {name}"
    action, fallback = entry()

    # Сначала пробуем API MyMusic, иначе — системные клавиши
    if action in ("play_pause", "next", "previous", "stop") and mymusic_command(action):
        return f"{action} -> MyMusic API"
    if action == "like":
        log.info("Лайк трека: жест распознан (интеграция с MyMusic like — TODO)")
        return "like"
    if action == "dislike":
        log.info("Дизлайк трека: жест распознан")
        return "dislike"
    if action.startswith("vol") or action in ("mute", "volume_mid"):
        apply_volume(action)
        return action
    if fallback:
        fallback()
        return f"{action} -> system media keys"
    return action


# ---------------------------------------------------------------------------
# WebSocket сервер
# ---------------------------------------------------------------------------

async def ws_handler(ws):
    peer = getattr(ws, "remote_address", None)
    log.info("Клиент подключился: %s", peer)
    await ws.send(json.dumps({"type": "hello", "os": SYSTEM,
                              "mymusic_api": bool(MYMUSIC_URL)}))
    try:
        async for raw in ws:
            try:
                msg = json.loads(raw)
            except json.JSONDecodeError:
                continue
            if msg.get("type") == "gesture":
                name = msg.get("name", "")
                result = handle_gesture(name, msg.get("extra"))
                log.info("Жест: %-14s -> %s", name, result)
                await ws.send(json.dumps({"type": "ack", "gesture": name, "result": result}))
            elif msg.get("type") == "ping":
                await ws.send(json.dumps({"type": "pong"}))
    except websockets.ConnectionClosed:
        pass
    finally:
        log.info("Клиент отключился: %s", peer)


async def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8765)
    args = ap.parse_args()
    if not MYMUSIC_URL:
        log.info("MYMUSIC_URL не задан — управление через системные медиа-клавиши "
                 "(MyMusic их тоже слушает). Для прямого API: export MYMUSIC_URL=http://127.0.0.1:37539")
    try:
        async with websockets.serve(ws_handler, args.host, args.port):
            log.info("Gesture Remote сервер запущен: ws://%s:%d  (ОС: %s)",
                     args.host, args.port, SYSTEM)
            await asyncio.Future()
    except OSError as e:
        if getattr(e, "errno", None) in (errno.EADDRINUSE, errno.EACCES):
            log.error("Порт %d уже занят или недоступен (%s).", args.port, e)
            log.error("Вероятно, предыдущий экземпляр сервера ещё работает. Проверьте:")
            log.error("  ss -tlnp | grep %d      # найти процесс на порту", args.port)
            log.error("  pkill -f 'python.*server.py'   # остановить старый сервер")
            log.error("Или запустите на другом порту: python server.py --port 8766")
            sys.exit(1)
        raise


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        print("\nСервер остановлен.")
