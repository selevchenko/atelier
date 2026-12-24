#!/bin/bash
# UI smoke по демо-стенду. Сначала запустите ./start_defense.sh.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
if ! curl -fsS --max-time 2 http://127.0.0.1:8084/health >/dev/null 2>&1; then
  echo "Демо-стенд не запущен. Сначала выполните ./start_defense.sh" >&2
  exit 1
fi
if [ ! -d tests/ui/node_modules/playwright-core ]; then
  echo "Устанавливаю Playwright Core..."
  ( cd tests/ui && npm install --no-audit --no-fund )
fi
node tests/ui/smoke.js
