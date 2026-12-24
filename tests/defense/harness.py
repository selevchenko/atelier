# -*- coding: utf-8 -*-
"""Мини-стенд для модульных API-проверок без внешних зависимостей."""
from __future__ import annotations

import json
import os
import re
import subprocess
import urllib.error
import urllib.request
from pathlib import Path


class ApiError(RuntimeError):
    def __init__(self, status: int, body):
        self.status = status
        self.body = body
        super().__init__(f"HTTP {status}: {body}")


class Context:
    def __init__(self, base: str, log: Path | None = None):
        self.base = base.rstrip("/")
        self.log = log
        self.checks: list[tuple[str, str, bool]] = []
        self.module = "setup"
        self.state: dict = {}
        self.token: str | None = None

    def begin(self, name: str):
        self.module = name
        print(f"\n== {name} ==")

    def check(self, condition: bool, message: str, extra=None) -> bool:
        ok = bool(condition)
        self.checks.append((self.module, message, ok))
        suffix = "" if ok else (f" :: {str(extra)[:240]}" if extra is not None else "")
        print(("PASS  " if ok else "FAIL  ") + message + suffix)
        return ok

    def _request(self, method: str, path: str, token: str | None = None,
                 body=None, key: str | None = None, raw: bool = False):
        data = None if body is None else json.dumps(body).encode("utf-8")
        headers = {"Accept": "application/json"}
        if data is not None:
            headers["Content-Type"] = "application/json"
        if token:
            headers["Authorization"] = f"Bearer {token}"
        if key:
            headers["Idempotency-Key"] = key
        req = urllib.request.Request(self.base + path, data=data,
                                     method=method, headers=headers)
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                payload = resp.read()
                return resp.status, (payload if raw else (json.loads(payload) if payload else None))
        except urllib.error.HTTPError as e:
            payload = e.read()
            try:
                parsed = json.loads(payload.decode("utf-8"))
            except Exception:
                parsed = payload.decode("utf-8", "replace")
            raise ApiError(e.code, parsed) from None

    def request(self, method: str, path: str, token: str | None = None,
                body=None, key: str | None = None, expected=(200, 201), raw: bool = False):
        status, payload = self._request(method, path, token, body, key, raw)
        if status not in ((expected,) if isinstance(expected, int) else tuple(expected)):
            raise AssertionError(f"{method} {path}: HTTP {status}, ожидали {expected}")
        return payload

    def get(self, path, token=None, raw=False, expected=(200,)):
        return self.request("GET", path, token=token, raw=raw, expected=expected)

    def post(self, path, token=None, body=None, key=None, expected=(200, 201), raw=False):
        return self.request("POST", path, token=token, body=body, key=key,
                            expected=expected, raw=raw)

    def patch(self, path, token=None, body=None, expected=(200,)):
        return self.request("PATCH", path, token=token, body=body, expected=expected)

    def put(self, path, token=None, body=None, expected=(200,)):
        return self.request("PUT", path, token=token, body=body, expected=expected)

    def expect_error(self, status: int, method: str, path: str, token=None,
                     body=None, key=None):
        try:
            self._request(method, path, token, body, key)
        except ApiError as e:
            if e.status != status:
                raise AssertionError(f"{method} {path}: ожидали {status}, получили {e.status}: {e.body}")
            return e
        raise AssertionError(f"{method} {path}: ожидали ошибку {status}, но запрос прошёл")

    def login(self, login_name: str, password: str, label: str | None = None):
        data = self.post("/api/v2/auth/login", body={"login": login_name, "password": password})
        token = data["token"]
        if label:
            self.state[label] = token
            self.state[label + "_account"] = data["account"]
        return token, data["account"]

    def finish(self) -> int:
        failed = sum(1 for _, _, ok in self.checks if not ok)
        print(f"\nИтого проверок: {len(self.checks)}, успешно: {len(self.checks) - failed}, ошибок: {failed}")
        for module, message, ok in self.checks:
            if not ok:
                print(f"  FAIL [{module}] {message}")
        return failed


def route_coverage(openapi: Path, log: Path) -> tuple[int, int, list[str]]:
    """Сопоставить вызовы из access-лога с операциями OpenAPI."""
    import yaml
    spec = yaml.safe_load(openapi.read_text(encoding="utf-8"))
    templates: list[tuple[str, str, re.Pattern]] = []
    for path, item in spec["paths"].items():
        for method in item:
            if method.lower() not in {"get", "post", "put", "patch", "delete"}:
                continue
            pattern = re.sub(r"\{[^/{}]+\}",
                             lambda m: r"[^/]+", path.lstrip("/"))
            templates.append((method.upper(), path, re.compile("^" + pattern + "$")))
    seen: set[tuple[str, str]] = set()
    if log.exists():
        for line in log.read_text(encoding="utf-8", errors="replace").splitlines():
            m = re.search(r"\s+(GET|POST|PUT|PATCH|DELETE)\s+(\S+)\s+\[(\d+)\]", line)
            if not m:
                continue
            method, path = m.group(1), m.group(2).split("?", 1)[0].lstrip("/")
            for smethod, spec_path, pattern in templates:
                if method == smethod and pattern.match(path):
                    seen.add((smethod, spec_path))
                    break
    missing = [f"{m} {p}" for m, p, _ in templates if (m, p) not in seen]
    return len(seen), len(templates), missing


def sql(query: str) -> str:
    """Выполнить SQL на тестовой БД (нужны PGHOST/PGPORT/PGUSER/PGDATABASE)."""
    db = os.environ.get("PGDATABASE") or os.environ.get("ATELIER_DB_NAME")
    cmd = ["psql", "-X", "-q", "-At", "-F", "\t", "-v", "ON_ERROR_STOP=1"]
    if db:
        cmd += ["-d", db]
    cmd += ["-c", query]
    p = subprocess.run(cmd, text=True, capture_output=True, timeout=30)
    if p.returncode != 0:
        raise RuntimeError(f"psql failed: {p.stderr.strip()}")
    return p.stdout.strip()
