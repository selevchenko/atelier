#!/bin/bash
# Запуск AVD Medium_Phone, установка release APK 3 и открытие приложения.
# API должен быть поднят на 8084 (./start_defense.sh). Эмулятор ходит на 10.0.2.2.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
ANDROID_HOME="${ANDROID_HOME:-/home/nya/Android/Sdk}"
export ANDROID_HOME
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
APK="${ATELIER_APK:-$ROOT/release/atelier-v2.apk}"
AVD="${ATELIER_AVD:-Medium_Phone}"

if ! curl -fsS --max-time 2 http://127.0.0.1:8084/health >/dev/null 2>&1; then
  echo "API 8084 не запущен. Сначала выполните ./start_defense.sh" >&2
  exit 1
fi
if [ ! -f "$APK" ]; then
  echo "APK не найден: $APK; пробую получить из GitHub Release..."
  mkdir -p "$ROOT/release"
  if ! gh release download v2.0.0-build.3 --repo selevchenko/atelier \
       --pattern atelier-v2.apk --dir "$ROOT/release" >/dev/null 2>&1; then
    echo "Не удалось получить APK. Укажите ATELIER_APK=/путь/atelier-v2.apk" >&2
    exit 1
  fi
fi
if ! adb devices | grep -q '^emulator-'; then
  echo "Запуск $AVD..."
  nohup emulator -avd "$AVD" -no-snapshot-load > "$ROOT/_build/emulator.log" 2>&1 &
fi
adb wait-for-device
for i in $(seq 1 180); do
  if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then
    break
  fi
  sleep 2
done
if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" != "1" ]; then
  echo "Эмулятор не загрузился. Лог: _build/emulator.log" >&2
  exit 1
fi
# Для проверки требования о МСК при устройстве в UTC.
adb shell settings put global auto_time_zone 0 >/dev/null 2>&1 || true
adb shell cmd alarm set-timezone UTC >/dev/null 2>&1 || true
echo "Часовой пояс эмулятора: $(adb shell getprop persist.sys.timezone 2>/dev/null | tr -d '\r')"
adb install -r "$APK"
adb shell am start -n ru.sfedu.atelier.atelier_app/.MainActivity
sleep 4
adb shell dumpsys activity activities 2>/dev/null | grep -m1 'mResumedActivity' || true
echo "Приложение открыто в эмуляторе. API: http://10.0.2.2:8084"
