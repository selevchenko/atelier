# -*- coding: utf-8 -*-
"""Временная блокировка, роли, защита последнего администратора и forced."""
import datetime


def _date(days):
    return (datetime.date.today() + datetime.timedelta(days=days)).isoformat()


def run(ctx):
    ctx.begin("security")
    admin = ctx.state["admin"]
    cutter = ctx.state["cutter"]
    client = ctx.state["client"]
    admin2, _ = ctx.login("admin2", "admin123", "admin2")

    orders = ctx.get("/api/v2/orders", admin)["items"]
    order1 = next(o for o in orders if o["number"] == "АТ-2026-000001")
    order2 = next(o for o in orders if o["number"] == "АТ-2026-000002")
    order3 = next(o for o in orders if o["number"] == "АТ-2026-000003")

    cutter_id = "00000000-0000-0000-0000-000000000203"
    blocked = ctx.patch(f"/api/v2/admin/employees/{cutter_id}", admin, body={
        "blocked_until": _date(7),
        "block_reason": "Проверка блокировки",
        "reason": "Проверка блокировки",
    })
    ctx.check(blocked.get("id") == cutter_id,
              "временная блокировка установлена", blocked.get("blocked_until"))
    ctx.expect_error(401, "GET", "/api/v2/auth/me", token=cutter)
    ctx.expect_error(403, "POST", "/api/v2/auth/login",
                     body={"login": "cutter1", "password": "cutter123"})
    ctx.check(True, "блокировка отзывает сессию и запрещает вход")

    detail = ctx.get(f"/api/v2/orders/{order1['id']}", admin)
    ctx.check(detail["status"] == "awaiting_measurement",
              "заказ заблокированного остаётся в ожидании")
    ctx.check(not any(a["status"] == "booked" for a in detail["appointments"]),
              "будущие записи отменены")
    slots = ctx.get(f"/api/v2/slots?order_id={order1['id']}&kind=measurement",
                    client)
    ctx.check(len(slots["items"]) > 0,
              "клиент видит свободные слоты после блокировки",
              len(slots["items"]))

    ctx.patch(f"/api/v2/admin/employees/{cutter_id}", admin, body={
        "blocked_until": "", "block_reason": "",
        "reason": "Снятие проверочной блокировки"})
    cutter, _ = ctx.login("cutter1", "cutter123", "cutter")
    ctx.check(bool(cutter), "вход после снятия блокировки")
    ctx.check(ctx.get("/api/v2/auth/me", cutter)["account"]["roles"] == ["cutter"],
              "роль закройщика восстановлена")

    # Смена роли и возврат.
    ctx.patch(f"/api/v2/admin/employees/{cutter_id}", admin,
              body={"role": "seamstress", "reason": "Проверка смены роли"})
    temp, account = ctx.login("cutter1", "cutter123")
    ctx.check(account["roles"] == ["seamstress"],
              "роль применена к аккаунту", account["roles"])
    ctx.patch(f"/api/v2/admin/employees/{cutter_id}", admin,
              body={"role": "cutter", "reason": "Возврат роли"})
    cutter, _ = ctx.login("cutter1", "cutter123", "cutter")
    ctx.check(cutter is not None, "роль закройщика возвращена")

    # Последний администратор.
    admin2_id = "00000000-0000-0000-0000-000000000210"
    admin1_id = "00000000-0000-0000-0000-000000000209"
    ctx.patch(f"/api/v2/admin/employees/{admin2_id}", admin, body={
        "blocked_until": _date(7),
        "block_reason": "Проверка последнего администратора",
        "reason": "Проверка последнего администратора",
    })
    ctx.expect_error(409, "PATCH", f"/api/v2/admin/employees/{admin1_id}", admin,
                     body={"blocked_until": _date(7),
                           "block_reason": "Нельзя", "reason": "Нельзя"})
    ctx.check(True, "последнего активного администратора заблокировать нельзя")
    ctx.patch(f"/api/v2/admin/employees/{admin2_id}", admin, body={
        "blocked_until": "", "block_reason": "",
        "reason": "Снятие проверочной блокировки"})

    # Принудительные операции с основанием.
    forced_status = ctx.post(f"/api/v2/admin/orders/{order3['id']}/force",
                             admin, body={
                                 "status": "in_progress",
                                 "reason": "Проверка forced",
                             })
    ctx.check(forced_status["status"] == "in_progress",
              "принудительный статус применён", forced_status["status"])
    forced_final = ctx.post(f"/api/v2/admin/orders/{order2['id']}/force-final",
                            admin, body={
                                "amount": 0,
                                "reason": "Проверка forced итога",
                            })
    ctx.check(forced_final["id"] == order2["id"],
              "принудительный итог ниже аванса применён")
    forced_stock = ctx.post(
        "/api/v2/materials/00000000-0000-0000-0000-000000000401/adjust", admin,
        body={"delta": 1, "basis": "Проверка forced склада",
              "force": True, "reason": "Проверка forced склада"})
    ctx.check(forced_stock["id"] == "00000000-0000-0000-0000-000000000401",
              "принудительная корректировка склада применена")

    audit = ctx.get("/api/v2/admin/audit?q=forced&limit=50", admin)
    rows = audit["items"]
    ctx.check(any(r.get("forced") for r in rows) and
              any(r.get("reason") for r in rows),
              "forced-операции отражены в аудите с причиной", len(rows))
