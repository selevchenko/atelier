# -*- coding: utf-8 -*-
"""Заказ: создание, оплата, действия, готовность, выдача, PDF и отмена."""
import uuid


def run(ctx):
    ctx.begin("orders")
    receiver = ctx.state["receiver"]
    cutter = ctx.state["cutter"]
    seamstress = ctx.state["seamstress"]
    storekeeper = ctx.state["storekeeper"]
    client2 = "00000000-0000-0000-0000-000000000103"
    service_buttons = "00000000-0000-0000-0000-000000000507"

    order = ctx.post("/api/v2/orders", receiver, body={
        "client_id": client2,
        "cutter_id": "00000000-0000-0000-0000-000000000203",
        "repair_name": "Брюки (defense)",
        "services": [{"card_id": service_buttons, "quantity": 1}],
        "extra_materials": [{"material_id": "00000000-0000-0000-0000-000000000405",
                             "quantity": 2}],
    }, key="def-order-" + uuid.uuid4().hex[:8])
    oid = order["id"]
    ctx.state["defense_order"] = oid
    ctx.check(order["status"] == "awaiting_payment",
              "ремонтный заказ создан и ожидает аванс", order["status"])
    ctx.check(order["requires_measurement"] is False,
              "ремонтный заказ не требует замера")
    ctx.check(len(order["services"]) == 1, "заказ содержит услугу")

    noted = ctx.post(f"/api/v2/orders/{oid}/notes", receiver, body={
        "type": "internal", "text": "Проверка модульного стенда"})
    ctx.check(any(n.get("text") == "Проверка модульного стенда"
                  for n in noted.get("notes", [])),
              "заметка добавлена приёмщиком")

    notified = ctx.post(f"/api/v2/orders/{oid}/notify", receiver, body={
        "comment": "Проверка ручного уведомления"})
    ctx.check(bool(notified.get("number")), "ручное уведомление отправлено")

    advance = order["totals"]["advance_required"]
    paid = ctx.post(f"/api/v2/orders/{oid}/payments", receiver, body={
        "kind": "advance", "amount": advance, "method": "cash",
        "purpose": "Аванс (defense)",
    })
    ctx.check(paid["status"] == "in_progress",
              "после аванса ремонтный заказ передан в работу", paid["status"])

    # Заявка на выдачу материала и выдача кладовщиком.
    material = next(m for m in paid["materials"] if m.get("id"))
    issue = ctx.post("/api/v2/issue-requests", cutter, body={
        "order_id": oid,
        "order_material_id": material["id"],
        "quantity": 0.5,
        "employee_id": "00000000-0000-0000-0000-000000000203",
    })
    ctx.check(issue.get("status") == "created",
              "закройщик создал заявку на выдачу", issue.get("status"))
    issues = ctx.get("/api/v2/issue-requests", storekeeper)["items"]
    row = next((x for x in issues if x["id"] == issue["id"]), None)
    ctx.check(row is not None, "заявка видна кладовщику")
    issued = ctx.post(f"/api/v2/issue-requests/{issue['id']}/issue", storekeeper)
    ctx.check(issued.get("status") == "issued",
              "кладовщик выдал материал по заявке", issued.get("status"))

    for action, token, actor in [
        ("cutting", cutter, "закройщик"),
        ("sewing", seamstress, "швея"),
        ("quality_check", cutter, "закройщик"),
        ("ready", cutter, "закройщик"),
    ]:
        detail = ctx.post(f"/api/v2/orders/{oid}/actions", token,
                          body={"action": action, "comment": f"Defense: {action}"})
        ctx.check(detail["number"] == order["number"],
                  f"действие {action} выполнено ({actor})", detail.get("status"))

    ready = ctx.get(f"/api/v2/orders/{oid}", receiver)
    ctx.check(ready["status"] == "ready", "заказ готов после действий",
              ready["status"])
    final_work = 1000
    final = ctx.patch(f"/api/v2/orders/{oid}/final-work", receiver,
                      body={"amount": final_work})
    ctx.check(final["totals"].get("final_total") is not None,
              "итоговая стоимость работ назначена", final.get("totals"))
    balance = float(final["totals"]["final_total"]) - float(
        final["totals"]["paid_total"])
    ctx.post(f"/api/v2/orders/{oid}/payments", receiver, body={
        "kind": "final", "amount": balance, "method": "card",
        "purpose": "Остаток (defense)",
    })
    issued = ctx.post(f"/api/v2/orders/{oid}/issue", receiver)
    ctx.check(issued["status"] == "issued", "заказ выдан после полной оплаты",
              issued["status"])
    pdf = ctx.get(f"/api/v2/orders/{oid}/work-order", receiver, raw=True)
    ctx.check(pdf.startswith(b"%PDF"), "PDF заказ-наряда сформирован")

    # Отмена отдельного заказа приёмщиком.
    cancelled = ctx.post("/api/v2/orders", receiver, body={
        "client_id": client2,
        "repair_name": "Брюки (defense cancel)",
        "services": [{"card_id": service_buttons, "quantity": 1}],
        "extra_materials": [],
    }, key="def-cancel-" + uuid.uuid4().hex[:8])
    cancelled = ctx.post(f"/api/v2/orders/{cancelled['id']}/cancel", receiver,
                         body={"reason": "Проверка отмены"})
    ctx.check(cancelled["status"] == "cancelled",
              "заказ отменён приёмщиком с причиной", cancelled["status"])
