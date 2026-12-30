#!/usr/bin/env python3
"""Тестовый клиент: шлёт все жесты на сервер без камеры (для проверки связки).

Запуск:  python test_client.py [host] [port] [gest...]
Пример:  python test_client.py localhost 8766 open_palm peace thumbs_up
"""
import asyncio, json, sys
import websockets

async def main():
    host = sys.argv[1] if len(sys.argv) > 1 else "localhost"
    port = int(sys.argv[2]) if len(sys.argv) > 2 else 8765
    gestures = sys.argv[3:] or ["open_palm", "peace", "ok", "fist", "thumbs_up"]
    async with websockets.connect(f"ws://{host}:{port}") as ws:
        print("hello:", await ws.recv())
        for g in gestures:
            await ws.send(json.dumps({"type": "gesture", "name": g}))
            print("ack:", await ws.recv())
            await asyncio.sleep(0.3)

asyncio.run(main())
