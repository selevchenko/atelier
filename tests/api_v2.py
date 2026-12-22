#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Сквозная проверка REST API «Ателье» версии 2.0.

Запускать на демонстрационной базе после start_demo_v2.sh. Скрипт изменяет
данные (создаёт заявку на выдачу, заказ и платёж), поэтому после прогона
демонстрационную базу нужно пересоздать.
"""
from __future__ import annotations

import argparse
import json
import sys
import time
import urllib.error
import urllib.request
from typing import Any


class ApiError(RuntimeError):
    def __init__(self, status: int, body: Any):
        self.status = status
        self.body = body
        super().__init__(f"HTTP {status}: {body}")


def call(base: str, method: str, path: str, token: str | None = None,
         body: dict[str, Any] | None = None,
         expected: int | tuple[int, ...] = (200, 201)) -> Any:
    data = None if body is None else json.dumps(body).encode("utf-8")
    headers = {"Accept": "application/json"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(base.rstrip("/") + path, data=data,
                                 method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            raw = resp.read()
            status = resp.status
    except urllib.error.HTTPError as e:
        raw = e.read()
        status = e.code
        try:
            parsed = json.loads(raw.decode("utf-8"))
        except Exception:
            parsed = raw.decode("utf-8", "replace")
        raise ApiError(status, parsed)
    if status not in ((expected,) if isinstance(expected, int) else expected):
        raise AssertionError(f"{method} {path}: HTTP {status}, ожидали {expected}")
    if not raw:
        return None
    try:
        return json.loads(raw.decode("utf-8"))
    except Exception:
        return raw


def check(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)
    print("OK:", message)


def login(base: str, login_name: str, password: str) -> tuple[str, dict[str, Any]]:
    data = call(base, "POST", "/api/v2/auth/login",
                body={"login": login_name, "password": password}, expected=200)
    return data["token"], data["account"]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", default="http://127.0.0.1:8084")
    args = parser.parse_args()
    base = args.base

    # Публичный каталог без авторизации.
    catalog = call(base, "GET", "/api/v2/catalog")["items"]
    check(len(catalog) >= 7, "публичный каталог доступен без входа")
    check(any("Нужен замер" in str(x.get("requires_measurement")) for x in catalog)
          or any(x.get("requires_measurement") is True for x in catalog),
          "каталог различает карточки с замером и без")
    service_buttons = next(
        x for x in catalog if x.get("code") == "service_buttons")
    check(service_buttons.get("requires_measurement") is False,
          "замена пуговиц не требует замера")

    receiver_token, receiver = login(base, "receiver1", "receiver123")
    client_token, client = login(base, "+79990000001", "client123")
    storekeeper_token, _ = login(base, "storekeeper1", "storekeeper123")
    cutter_token, cutter = login(base, "cutter2", "cutter123")
    admin_token, _ = login(base, "admin1", "admin123")

    # Клиент видит только свои заказы и не видит ФИО сотрудников.
    client_orders = call(base, "GET", "/api/v2/orders",
                         token=client_token)["items"]
    check(len(client_orders) == 1, "клиент видит только свой заказ")
    detail = call(base, "GET", f"/api/v2/orders/{client_orders[0]['id']}",
                  token=client_token)
    check(detail.get("cutter_name") is None, "клиенту скрыто ФИО закройщика")
    check(detail.get("created_by_name") is None, "клиенту скрыт автор заказа")
    check(all(h.get("employee_name") is None for h in detail["history"]),
          "в истории клиента нет ФИО сотрудников")
    check(detail["services"] == [], "заказ может содержать 0 услуг")

    # Кладовщик не видит заказы и данные клиента.
    try:
        call(base, "GET", "/api/v2/orders", token=storekeeper_token)
        raise AssertionError("кладовщик получил список заказов")
    except ApiError as e:
        check(e.status == 403, "кладовщик не имеет доступа к заказам")
    purchases = call(base, "GET", "/api/v2/purchase-requests",
                     token=storekeeper_token)["items"]
    check(all("client_name" not in x for x in purchases),
          "в закупках кладовщику не передаётся клиент")
    check(all("garment_name" not in x for x in purchases),
          "в закупках кладовщику не передаётся изделие")

    # Заказ без замера: параметры услуги, заявка на выдачу, выдача.
    orders = call(base, "GET", "/api/v2/orders?scope=active",
                  token=cutter_token)["items"]
    order2 = next(o for o in orders if "000002" in str(o.get("number")))
    order2_detail = call(base, "GET", f"/api/v2/orders/{order2['id']}",
                         token=cutter_token)
    check(order2_detail["requires_measurement"] is False,
          "заказ на укорачивание брюк не требует замера")
    check(order2_detail["status"] == "in_progress",
          "простой заказ переходит в работу без записи на замер")
    check(len(order2_detail["services"]) == 1, "заказ с одной услугой")
    material = order2_detail["materials"][0]
    check(material["source"] == "warehouse", "материал заказа складской")

    issue = call(base, "POST", "/api/v2/issue-requests", token=cutter_token,
                 body={
                     "order_id": order2["id"],
                     "order_material_id": material["id"],
                     "quantity": 0.5,
                     "employee_id": cutter["employee_id"],
                 }, expected=(201,))
    check(issue["status"] == "created", "закройщик создал заявку на выдачу")
    issues = call(base, "GET", "/api/v2/issue-requests",
                  token=storekeeper_token)["items"]
    issue_row = next(x for x in issues if x["id"] == issue["id"])
    check("client_name" not in issue_row, "в выдаче нет клиента")
    check("garment_name" not in issue_row, "в выдаче нет изделия")
    issued = call(base, "POST", f"/api/v2/issue-requests/{issue['id']}/issue",
                  token=storekeeper_token, expected=200)
    check(issued["status"] == "issued", "кладовщик выдал материал")

    # Создание заказа без замера, оплата аванса и переход в работу.
    new_order = call(base, "POST", "/api/v2/orders", token=receiver_token,
                     body={
                         "client_id": client["client_id"],
                         "repair_name": "Брюки (API-тест)",
                         "services": [{
                             "card_id": service_buttons["id"],
                             "quantity": 1,
                         }],
                         "extra_materials": [],
                         "idempotency_key": f"api-v2-test-{int(time.time())}",
                     }, expected=(201,))
    check(new_order["requires_measurement"] is False,
          "заказ с заменой пуговиц создан без замера")
    check(new_order["status"] == "awaiting_payment",
          "новый заказ ожидает аванс")
    advance = new_order["totals"]["advance_required"]
    paid = call(base, "POST", f"/api/v2/orders/{new_order['id']}/payments",
                token=receiver_token,
                body={
                    "kind": "advance",
                    "amount": advance,
                    "method": "cash",
                    "purpose": "Аванс (API-тест)",
                    "idempotency_key": f"api-v2-pay-{int(time.time())}",
                }, expected=200)
    check(paid["status"] == "in_progress",
          "после аванса заказ без замера переходит в работу")
    check(paid["totals"]["paid_total"] == advance, "аванс учтён в итогах")

    # Административный контур.
    dashboard = call(base, "GET", "/api/v2/dashboard", token=admin_token)
    check("orders_by_status" in dashboard, "дашборд администратора доступен")
    employees = call(base, "GET", "/api/v2/admin/employees",
                     token=admin_token)["items"]
    check(len(employees) >= 10, "список сотрудников доступен администратору")
    cards = call(base, "GET", "/api/v2/admin/cards",
                 token=admin_token)["items"]
    check(len(cards) >= 7, "карточки доступны администратору")

    print("\nAPI v2: все проверки пройдены.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (AssertionError, ApiError, urllib.error.URLError) as e:
        print("FAIL:", e, file=sys.stderr)
        sys.exit(1)
