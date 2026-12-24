#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Запуск модульных defense-проверок API."""
from __future__ import annotations

import argparse
import sys
import traceback
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE))

from harness import Context, route_coverage  # noqa: E402

MODULES = [
    ("auth", "auth"),
    ("directory", "directory"),
    ("orders", "orders"),
    ("appointments", "appointments"),
    ("materials", "materials"),
    ("admin", "admin"),
    ("audit", "audit"),
    ("security", "security"),
    ("regression", "regression"),
]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", default="http://127.0.0.1:8094")
    parser.add_argument("--log", default=str(ROOT / "_build" / "test_api.log"))
    parser.add_argument("--openapi", default=str(ROOT / "docs" / "openapi_v2.yaml"))
    args = parser.parse_args()

    ctx = Context(args.base, Path(args.log))
    failures = 0
    for title, name in MODULES:
        try:
            mod = __import__(name)
            mod.run(ctx)
        except Exception:
            failures += 1
            print(f"\nFAIL  модуль {title} прерван:")
            traceback.print_exc(limit=4)

    failures += ctx.finish()
    seen, total, missing = route_coverage(Path(args.openapi), Path(args.log))
    print(f"\nAPI-маршруты: {seen}/{total} операций покрыты вызовами")
    if missing:
        print("Не покрыты:")
        for item in missing:
            print("  -", item)
        failures += 1
    print("\nDEFENSE API:", "OK" if failures == 0 else f"FAIL ({failures})")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
