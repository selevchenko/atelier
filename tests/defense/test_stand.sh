#!/bin/bash
# Отдельный тестовый стенд: PostgreSQL 55433 + API 8094 + БД atelier_test.
# Демо-стенд на 55432/8084 не затрагивается.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
export PGHOST=${PGHOST:-127.0.0.1}
export PGPORT=${PGPORT_TEST:-55433}
export PGUSER=${PGUSER:-postgres}
PGDATA=${PGDATA_TEST:-$ROOT/_build/pg_test/data}
SOCKETDIR="$ROOT/_build/pg_test"
API_PORT=${ATELIER_TEST_PORT:-8094}
API_PID="$ROOT/_build/test_api.pid"
API_LOG="$ROOT/_build/test_api.log"

stop_api() {
  if [ -f "$API_PID" ]; then
    pid=$(cat "$API_PID" 2>/dev/null || true)
    if [ -n "${pid:-}" ]; then
      kill -- -"$pid" 2>/dev/null || kill "$pid" 2>/dev/null || true
    fi
    rm -f "$API_PID"
  fi
}

stop_pg() {
  if [ -f "$PGDATA/PG_VERSION" ]; then
    pg_ctl -D "$PGDATA" -m fast -w stop >/dev/null 2>&1 || true
  fi
}

start() {
  stop_api
  mkdir -p "$SOCKETDIR"
  if ! pg_isready -q -h "$PGHOST" -p "$PGPORT"; then
    if [ ! -f "$PGDATA/PG_VERSION" ]; then
      mkdir -p "$PGDATA"
      initdb -D "$PGDATA" -U postgres --auth=trust >/dev/null
    fi
    pg_ctl -D "$PGDATA" \
      -o "-p $PGPORT -k $SOCKETDIR -h 127.0.0.1" \
      -l "$ROOT/_build/pg_test/postgres.log" -w start
  fi

  psql -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname='atelier_test';" >/dev/null
  dropdb --if-exists atelier_test >/dev/null 2>&1 || true
  createdb atelier_test
  cd "$ROOT/db"
  for f in 00_init.sql 01_schema.sql 02_helpers.sql 03_orders.sql \
           04_materials.sql 05_appointments.sql 06_triggers_roles.sql \
           07_seed.sql 08_audit.sql 09_admin.sql 10_role_notifications.sql; do
    psql -v ON_ERROR_STOP=1 -q -d atelier_test -f "$f" >/dev/null
  done
  cd "$ROOT"

  APP_DB_PASSWORD="${ATELIER_TEST_DB_PASSWORD:-$(openssl rand -hex 16)}"
  ( umask 077; printf '%s' "$APP_DB_PASSWORD" > "$ROOT/_build/test_db_password" )
  psql -v ON_ERROR_STOP=1 -q -d atelier_test -v app_pw="$APP_DB_PASSWORD" <<'SQL'
ALTER ROLE atelier_app PASSWORD :'app_pw';
SQL

  DART_BIN="$(command -v dart || true)"
  if [ -z "$DART_BIN" ] && [ -x "$ROOT/_build/flutter_sdk/flutter/bin/dart" ]; then
    DART_BIN="$ROOT/_build/flutter_sdk/flutter/bin/dart"
  fi
  [ -n "$DART_BIN" ] || { echo "Не найден dart" >&2; exit 1; }

  SECRET_FILE="$ROOT/_build/test_jwt_secret"
  if [ ! -s "$SECRET_FILE" ]; then
    ( umask 077; openssl rand -hex 32 > "$SECRET_FILE" )
  fi
  export HOME="$ROOT/_build/home"
  export PUB_CACHE="$ROOT/_build/pubcache"
  export ATELIER_DB_USER=atelier_app
  export ATELIER_DB_PASSWORD="$APP_DB_PASSWORD"
  export ATELIER_DB_HOST="$PGHOST"
  export ATELIER_DB_PORT="$PGPORT"
  export ATELIER_DB_NAME=atelier_test
  export ATELIER_JWT_SECRET="$(cat "$SECRET_FILE")"
  export ATELIER_PORT="$API_PORT"
  export ATELIER_SMS_DEBUG=1
  export ATELIER_CORS_ORIGINS="http://127.0.0.1:8082,http://127.0.0.1:8092"

  cd "$ROOT/server"
  "$DART_BIN" pub get >/dev/null 2>&1 || true
  : > "$API_LOG"
  setsid "$DART_BIN" run bin/server_v2.dart > "$API_LOG" 2>&1 &
  echo $! > "$API_PID"
  cd "$ROOT"

  for i in $(seq 1 60); do
    if curl -fsS --max-time 1 "http://127.0.0.1:$API_PORT/health" >/dev/null 2>&1; then
      echo "Тестовый API готов: http://127.0.0.1:$API_PORT (БД atelier_test, PostgreSQL $PGPORT)"
      return 0
    fi
    sleep 1
  done
  echo "Тестовый API не поднялся. Лог: $API_LOG" >&2
  tail -40 "$API_LOG" >&2 || true
  exit 1
}

restart_api() {
  stop_api
  if ! pg_isready -q -h "$PGHOST" -p "$PGPORT"; then
    echo "Тестовый PostgreSQL не запущен" >&2
    exit 1
  fi
  APP_DB_PASSWORD="$(cat "$ROOT/_build/test_db_password")"
  DART_BIN="$(command -v dart || true)"
  if [ -z "$DART_BIN" ] && [ -x "$ROOT/_build/flutter_sdk/flutter/bin/dart" ]; then
    DART_BIN="$ROOT/_build/flutter_sdk/flutter/bin/dart"
  fi
  [ -n "$DART_BIN" ] || { echo "Не найден dart" >&2; exit 1; }
  export HOME="$ROOT/_build/home"
  export PUB_CACHE="$ROOT/_build/pubcache"
  export ATELIER_DB_USER=atelier_app
  export ATELIER_DB_PASSWORD="$APP_DB_PASSWORD"
  export ATELIER_DB_HOST="$PGHOST"
  export ATELIER_DB_PORT="$PGPORT"
  export ATELIER_DB_NAME=atelier_test
  export ATELIER_JWT_SECRET="$(cat "$ROOT/_build/test_jwt_secret")"
  export ATELIER_PORT="$API_PORT"
  export ATELIER_SMS_DEBUG=1
  export ATELIER_CORS_ORIGINS="http://127.0.0.1:8082,http://127.0.0.1:8092"
  cd "$ROOT/server"
  setsid "$DART_BIN" run bin/server_v2.dart >> "$API_LOG" 2>&1 &
  echo $! > "$API_PID"
  cd "$ROOT"
  for i in $(seq 1 60); do
    if curl -fsS --max-time 1 "http://127.0.0.1:$API_PORT/health" >/dev/null 2>&1; then
      echo "Тестовый API перезапущен: http://127.0.0.1:$API_PORT"
      return 0
    fi
    sleep 1
  done
  echo "Тестовый API не перезапустился. Лог: $API_LOG" >&2
  exit 1
}

stop() {
  stop_api
  stop_pg
}

case "${1:-}" in
  start) start ;;
  stop) stop ;;
  restart_api) restart_api ;;
  status)
    pg_isready -h "$PGHOST" -p "$PGPORT" || true
    curl -fsS --max-time 2 "http://127.0.0.1:$API_PORT/health" || true
    ;;
  *) echo "usage: $0 start|stop|status" >&2; exit 2 ;;
esac
