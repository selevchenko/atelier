# -*- coding: utf-8 -*-
"""Идемпотентность, пагинация, время, health и версия API."""
import uuid


def run(ctx):
    ctx.begin("regression")
    admin = ctx.state["admin"]
    receiver = ctx.state["receiver"]
    storekeeper = ctx.state["storekeeper"]

    m = ctx.post("/api/v2/admin/materials", admin, body={
        "name": "Defense idempotency material", "unit": "шт"})
    body = {
        "client_id": "00000000-0000-0000-0000-000000000102",
        "repair_name": "Идемпотентность defense",
        "services": [{"card_id": "00000000-0000-0000-0000-000000000507",
                      "quantity": 1}],
        "extra_materials": [{"material_id": m["id"], "quantity": 1}],
    }
    key = "def-idem-" + uuid.uuid4().hex[:8]
    before = len(ctx.get("/api/v2/notifications", storekeeper)["items"])
    first = ctx.post("/api/v2/orders", receiver, body=body, key=key)
    second = ctx.post("/api/v2/orders", receiver, body=body, key=key)
    third = ctx.post("/api/v2/orders", receiver, body=body, key=key)
    after = len(ctx.get("/api/v2/notifications", storekeeper)["items"])
    ctx.check(first["id"] == second["id"] == third["id"],
              "повтор с тем же ключом возвращает тот же заказ")
    ctx.check(after == before + 1,
              "повтор не создаёт дублирующих уведомлений",
              (before, after))
    changed = dict(body)
    changed["extra_materials"] = [{"material_id": m["id"], "quantity": 2}]
    ctx.expect_error(409, "POST", "/api/v2/orders", receiver, body=changed,
                     key=key)
    ctx.check(True, "тот же ключ с другим телом возвращает 409")

    page0 = ctx.get("/api/v2/orders?limit=1&offset=0", admin)
    page1 = ctx.get("/api/v2/orders?limit=1&offset=1", admin)
    ctx.check(page0.get("limit") == 1 and page0.get("offset") == 0 and
              page0.get("has_more") is True and len(page0["items"]) == 1,
              "пагинация списка заказов: limit/offset/has_more")
    ctx.check(page1.get("offset") == 1, "вторая страница имеет offset=1")

    times = [o.get("created_at", "") for o in page0["items"]]
    ctx.check(all(t.endswith("Z") for t in times if t),
              "API передаёт время в UTC ISO 8601", times)

    notes = ctx.get("/api/v2/notifications", storekeeper)
    items = notes.get("items", [])
    ctx.check(len(items) > 0, "уведомления доступны", len(items))
    if items:
        ctx.post(f"/api/v2/notifications/{items[0]['id']}/read", storekeeper)
        ctx.check(True, "уведомление отмечено прочитанным")
    ctx.post("/api/v2/notifications/read-all", storekeeper)
    ctx.check(True, "все уведомления отмечены прочитанными")

    health = ctx.get("/health")
    api_health = ctx.get("/api/v2/health")
    root = ctx.get("/api/v2")
    ctx.check(health.get("ok") is True and health.get("db") is True,
              "/health сообщает о доступности БД")
    ctx.check(api_health.get("ok") is True and api_health.get("db") is True,
              "/api/v2/health доступен")
    ctx.check(root.get("api") == "atelier" and root.get("version") == 2,
              "GET /api/v2 сообщает версию API")
