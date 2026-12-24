# -*- coding: utf-8 -*-
"""Аудит: ПДн, события входа, заметки, forced и отсутствие секретов."""
import json


def run(ctx):
    ctx.begin("audit")
    admin = ctx.state["admin"]
    cutter = ctx.state["cutter"]
    phone = ctx.state.get("audit_client_phone", "+79990000077")

    rows = ctx.get(f"/api/v2/admin/audit?entity=client&q={phone}&limit=50",
                   admin)["items"]
    event = next((r for r in rows if r.get("action") == "insert"), None)
    ctx.check(event is not None, "аудит содержит вставку клиента", len(rows))
    blob = json.dumps(event or {}, ensure_ascii=False)
    ctx.check(phone in blob, "аудит хранит новое значение телефона")
    ctx.check(event is not None and event.get("actor_role_code") == "receiver",
              "аудит хранит роль автора", (event or {}).get("actor_role_code"))

    auth = ctx.get("/api/v2/admin/audit?entity=auth&q=%2B79990000001&limit=50",
                   admin)["items"]
    ctx.check(any(r.get("action") in ("login", "logout") for r in auth),
              "аудит хранит login/logout", len(auth))
    auth_blob = json.dumps(auth, ensure_ascii=False).lower()
    ctx.check(not any(k in auth_blob for k in
                      ("password_hash", '"token"', "jwt_secret", "sms-код")),
              "в аудите нет паролей, токенов и SMS-кодов")

    orders = ctx.get("/api/v2/orders", admin)["items"]
    order1 = next(o for o in orders if o["number"] == "АТ-2026-000001")
    ctx.post(f"/api/v2/orders/{order1['id']}/notes", cutter,
             body={"type": "internal", "text": "Defense audit note"})
    notes = ctx.get(
        "/api/v2/admin/audit?entity=order_note&q=Defense&limit=20",
        admin)["items"]
    ctx.check(any(r.get("order_id") == order1["id"] for r in notes),
              "аудит содержит заметку с заказом", len(notes))

    page = ctx.get(f"/api/v2/admin/audit?entity=client&q={phone}&limit=1",
                   admin)
    ctx.check("total" in page and "items" in page and len(page["items"]) <= 1,
              "фильтр и поиск возвращают страницу аудита")
