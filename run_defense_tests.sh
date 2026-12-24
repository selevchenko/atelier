#!/bin/bash
# Один запуск всех автоматических проверок на отдельном тестовом стенде.
# Демо-стенд 8082/8084 и БД atelier_v2 не затрагиваются.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
BASE="${DEFENSE_TEST_BASE:-http://127.0.0.1:8094}"

cleanup() {
  ./tests/defense/test_stand.sh stop >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

echo "=== 1. Flutter unit-тесты ==="
FLUTTER_BIN="$(command -v flutter || true)"
if [ -z "$FLUTTER_BIN" ] && [ -x "$ROOT/_build/flutter_sdk/flutter/bin/flutter" ]; then
  FLUTTER_BIN="$ROOT/_build/flutter_sdk/flutter/bin/flutter"
fi
if [ -n "$FLUTTER_BIN" ]; then
  ( cd app && HOME="$ROOT/_build/home" PUB_CACHE="$ROOT/_build/pubcache" "$FLUTTER_BIN" test )
else
  echo "Flutter не найден — пропуск unit-тестов" >&2
fi

echo "=== 2. Запуск отдельного тестового стенда ==="
./tests/defense/test_stand.sh start

echo "=== 3. Модульные defense-проверки (72 API-операции, 13 методик) ==="
# Для SQL-проверок (слоты вне допустимого диапазона).
export PGHOST="${PGHOST:-127.0.0.1}"
export PGPORT="${PGPORT_TEST:-55433}"
export PGUSER="${PGUSER:-postgres}"
export PGDATABASE=atelier_test
python3 tests/defense/run.py --base "$BASE" --log "$ROOT/_build/test_api.log"

echo "=== 4. Базовый сквозной API-тест (26 проверок) ==="
python3 tests/api_v2.py --base "$BASE"

echo "=== 5. Перезапуск API с сохранением сессии ==="
python3 tests/defense/session_restart.py prepare --base "$BASE"
./tests/defense/test_stand.sh restart_api
python3 tests/defense/session_restart.py verify --base "$BASE"

echo
echo "ВСЕ АВТОМАТИЧЕСКИЕ ПРОВЕРКИ ЗАВЕРШЕНЫ УСПЕШНО"
