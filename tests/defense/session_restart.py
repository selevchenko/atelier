#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Проверка сохранения сессии после полной остановки/перезапуска API."""
import argparse
import json
import sys
import urllib.error
import urllib.request
from pathlib import Path


def call(base, method, path, token=None, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(base + path, data=data, method=method)
    req.add_header("Accept", "application/json")
    if data is not None:
        req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    with urllib.request.urlopen(req, timeout=20) as resp:
        return resp.status, json.loads(resp.read() or b"null")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("action", choices=["prepare", "verify"])
    p.add_argument("--base", default="http://127.0.0.1:8094")
    p.add_argument("--token-file", default="_build/test_session_token")
    args = p.parse_args()
    path = Path(args.token_file)
    if args.action == "prepare":
        _, data = call(args.base, "POST", "/api/v2/auth/login",
                       body={"login": "admin1", "password": "admin123"})
        path.write_text(data["token"], encoding="utf-8")
        print("Сессия подготовлена; токен сохранён")
        return 0
    token = path.read_text(encoding="utf-8")
    try:
        status, data = call(args.base, "GET", "/api/v2/auth/me", token=token)
    except urllib.error.HTTPError as e:
        print(f"FAIL: сессия не пережила перезапуск (HTTP {e.code})")
        return 1
    ok = status == 200 and data.get("account", {}).get("login") == "admin1"
    print(("PASS: сессия сохранилась после перезапуска API" if ok else
           "FAIL: после перезапуска получен не тот аккаунт"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
