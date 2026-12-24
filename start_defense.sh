#!/bin/bash
# Запуск демонстрационного стенда для защиты и открытие браузера.
# Полностью пересоздаёт atelier_v2, поднимает PostgreSQL/API/веб.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

# Для защиты без интернета веб-сборка должна содержать локальный CanvasKit.
if [ ! -f app/build/web/index.html ] || ! grep -q '"useLocalCanvasKit":true' app/build/web/flutter_bootstrap.js; then
  FLUTTER_BIN="$(command -v flutter || true)"
  if [ -z "$FLUTTER_BIN" ] && [ -x "$ROOT/_build/flutter_sdk/flutter/bin/flutter" ]; then
    FLUTTER_BIN="$ROOT/_build/flutter_sdk/flutter/bin/flutter"
  fi
  if [ -n "$FLUTTER_BIN" ]; then
    echo "Собираю веб-версию с локальным CanvasKit..."
    ( cd app && HOME="$ROOT/_build/home" PUB_CACHE="$ROOT/_build/pubcache" \
      "$FLUTTER_BIN" build web --no-web-resources-cdn \
      --dart-define=API_BASE=http://127.0.0.1:8084 >/dev/null )
  else
    echo "Веб-сборка отсутствует, а Flutter не найден" >&2
    exit 1
  fi
fi

LOG="$ROOT/_build/defense_stand.log"
./start_demo_v2.sh > "$LOG" 2>&1 &
STAND_PID=$!
cleanup() {
  kill -TERM "$STAND_PID" 2>/dev/null || true
  wait "$STAND_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

for i in $(seq 1 60); do
  if curl -fsS --max-time 1 http://127.0.0.1:8084/health >/dev/null 2>&1 \
     && curl -fsS --max-time 1 http://127.0.0.1:8082/ >/dev/null 2>&1; then
    break
  fi
  sleep 1
done
if ! curl -fsS --max-time 1 http://127.0.0.1:8084/health >/dev/null 2>&1; then
  echo "Стенд не поднялся. Лог: $LOG" >&2
  tail -40 "$LOG" >&2 || true
  exit 1
fi

cat <<'TXT'
Стенд «Ателье» 2.0 готов:
  Демо: http://127.0.0.1:8082
  API:  http://127.0.0.1:8084

Клиенты: +79990000001, +79990000002, +79990000004 / client123
Приёмщик: receiver1 / receiver123
Закройщик: cutter1 / cutter123
Швея: seamstress1 / seamstress123
Кладовщик: storekeeper1 / storekeeper123
Администратор: admin1 / admin123
SMS-код в демо показывается на экране.
TXT

if [ "${NO_OPEN:-0}" != "1" ]; then
  if command -v xdg-open >/dev/null 2>&1; then
    xdg-open http://127.0.0.1:8082 >/dev/null 2>&1 &
  elif command -v open >/dev/null 2>&1; then
    open http://127.0.0.1:8082 >/dev/null 2>&1 &
  else
    echo "Откройте вручную: http://127.0.0.1:8082"
  fi
fi
echo "Проверки (в другом терминале): ./run_defense_tests.sh"
echo "UI smoke: ./run_ui_smoke.sh"
echo "Android: ./start_android_emulator.sh"
echo "Ctrl+C — остановить API и веб-сервер."
wait "$STAND_PID"
