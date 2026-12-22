#!/bin/bash
# Запуск демонстрационного стенда «Ателье» версии 2.0:
# PostgreSQL + API v2 (8084) + веб-сборка (8082).
# Внимание: база atelier_v2 пересоздаётся из скриптов db/.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

export PGHOST=${PGHOST:-127.0.0.1}
export PGPORT=${PGPORT:-55432}
export PGUSER=${PGUSER:-postgres}
PGDATA=${PGDATA:-$ROOT/_build/pg/data}
mkdir -p "$ROOT/_build/pg"

# Остановить ранее запущенные процессы именно v2-стенда. Процессы
# запускаются через setsid, поэтому kill -- -PID завершает группу целиком
# (dart run порождает дочерний процесс, одного PID обёртки недостаточно).
stop_v2() {
  for pidfile in _build/api_v2.pid _build/web_v2.pid; do
    if [ -f "$pidfile" ]; then
      pid=$(cat "$pidfile" 2>/dev/null || true)
      if [ -n "${pid:-}" ]; then
        kill -- -"$pid" 2>/dev/null || kill "$pid" 2>/dev/null || true
      fi
      rm -f "$pidfile"
    fi
  done
}
stop_v2
cleanup() { stop_v2; }
trap cleanup EXIT INT TERM

# PostgreSQL: если сервер уже принимает подключения (например, запущен
# вручную или другим стендом), используем его и не пытаемся поднять второй.
if ! pg_isready -q; then
  if [ ! -f "$PGDATA/PG_VERSION" ]; then
    echo "Инициализация каталога PostgreSQL: $PGDATA"
    mkdir -p "$PGDATA"
    initdb -D "$PGDATA" -U postgres --auth=trust >/dev/null
  fi
  pg_ctl -D "$PGDATA" \
    -o "-p $PGPORT -k $ROOT/_build/pg -h 127.0.0.1" \
    -l "$ROOT/_build/pg/postgres.log" -w start
fi

# Пересоздание учебной БД v2.
psql -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname='atelier_v2';" >/dev/null
dropdb --if-exists atelier_v2 >/dev/null 2>&1 || true
createdb atelier_v2
cd "$ROOT/db"
for f in 00_init.sql 01_schema.sql 02_helpers.sql 03_orders.sql \
         04_materials.sql 05_appointments.sql 06_triggers_roles.sql 07_seed.sql \
         08_audit.sql 09_admin.sql 10_role_notifications.sql; do
  echo "apply db/$f"
  psql -v ON_ERROR_STOP=1 -q -d atelier_v2 -f "$f"
done

# API v2 подключается сервисной ролью atelier_app (не postgres).
APP_DB_PASSWORD="${ATELIER_DB_PASSWORD:-$(openssl rand -hex 16)}"
psql -v ON_ERROR_STOP=1 -q -d atelier_v2 -v app_pw="$APP_DB_PASSWORD" <<'SQL'
ALTER ROLE atelier_app PASSWORD :'app_pw';
SQL
export ATELIER_DB_USER=atelier_app
export ATELIER_DB_PASSWORD="$APP_DB_PASSWORD"

# API v2.
cd "$ROOT/server"
DART_BIN="$(command -v dart || true)"
if [ -z "$DART_BIN" ] && [ -x "$ROOT/_build/flutter_sdk/flutter/bin/dart" ]; then
  DART_BIN="$ROOT/_build/flutter_sdk/flutter/bin/dart"
fi
if [ -z "$DART_BIN" ]; then
  echo "Не найден dart. Установите Flutter/Dart или укажите PATH." >&2
  exit 1
fi
export HOME="$ROOT/_build/home"
export PUB_CACHE="$ROOT/_build/pubcache"
if [ -z "${ATELIER_JWT_SECRET:-}" ]; then
  SECRET_FILE="$ROOT/_build/jwt_secret"
  if [ ! -s "$SECRET_FILE" ]; then
    ( umask 077; openssl rand -hex 32 > "$SECRET_FILE" )
    chmod 600 "$SECRET_FILE"
  fi
  export ATELIER_JWT_SECRET="$(cat "$SECRET_FILE")"
fi
export ATELIER_PORT="${ATELIER_PORT:-8084}"
export ATELIER_SMS_DEBUG=1
export ATELIER_CORS_ORIGINS="http://127.0.0.1:8082,http://localhost:8082"
"$DART_BIN" pub get >/dev/null 2>&1 || true
setsid "$DART_BIN" run bin/server_v2.dart > "$ROOT/_build/api_v2.log" 2>&1 &
echo $! > "$ROOT/_build/api_v2.pid"

# Веб-сборка.
if [ ! -f "$ROOT/app/build/web/index.html" ]; then
  echo "Нет веб-сборки app/build/web. Соберите: cd app && flutter build web --dart-define=API_BASE=http://127.0.0.1:8084" >&2
  exit 1
fi
# В сборке не должно быть старых авто-логин страниц.
rm -f "$ROOT/app/build/web"/auto_*.html
cd "$ROOT/app/build/web"
setsid python3 -m http.server 8082 --bind 127.0.0.1 > "$ROOT/_build/web_v2.log" 2>&1 &
echo $! > "$ROOT/_build/web_v2.pid"

cat <<'TXT'
Стенд «Ателье» 2.0 запущен:
  API  http://127.0.0.1:8084
  Демо http://127.0.0.1:8082
Логи: _build/api_v2.log, _build/web_v2.log
Остановить: kill $(cat _build/api_v2.pid) $(cat _build/web_v2.pid)

Демонстрационные аккаунты:
  клиенты: +79990000001, +79990000002, +79990000004 — пароль client123
  (клиент +79990000003 намеренно не активирован)
  приёмщики: receiver1/receiver2 — receiver123
  закройщики: cutter1/cutter2 — cutter123
  швеи: seamstress1/seamstress2 — seamstress123
  кладовщики: storekeeper1/storekeeper2 — storekeeper123
  администраторы: admin1/admin2 — admin123

SMS-код в прототипе показывается на экране (ATELIER_SMS_DEBUG=1).
TXT
wait
