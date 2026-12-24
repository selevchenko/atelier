# -*- coding: utf-8 -*-
"""Материалы, склад, закупки и выдача."""
import uuid


def _cycle_order(ctx, receiver, material_id):
    return ctx.post("/api/v2/orders", receiver, body={
        "client_id": "00000000-0000-0000-0000-000000000102",
        "repair_name": "Материалы defense",
        "services": [{"card_id": "00000000-0000-0000-0000-000000000507",
                      "quantity": 1}],
        "extra_materials": [{"material_id": material_id, "quantity": 2}],
    }, key="def-mat-" + uuid.uuid4().hex[:8])


def run(ctx):
    ctx.begin("materials")
    admin = ctx.state["admin"]
    receiver = ctx.state["receiver"]
    storekeeper = ctx.state["storekeeper"]

    # Создание материала администратором.
    material = ctx.post("/api/v2/admin/materials", admin, body={
        "name": "Defense material A", "unit": "шт"})
    ctx.state["defense_material_a"] = material["id"]
    ctx.check(material["price"] is None and material["stock_qty"] == 0,
              "новый материал создан без цены и остатка")

    # Закупка по заявке: создание заявки, цена, аванс, приёмка.
    order = _cycle_order(ctx, receiver, material["id"])
    ctx.check(order["status"] == "created",
              "заказ с неоценённым материалом создан", order["status"])
    requests = ctx.get("/api/v2/purchase-requests", storekeeper)["items"]
    request = next(r for r in requests if r["material"] == "Defense material A")
    ctx.check(request["status"] == "created",
              "автоматическая заявка на закупку создана", request["status"])
    priced = ctx.post(f"/api/v2/purchase-requests/{request['id']}/price",
                      storekeeper, body={"price": 123, "supplier": "Defense"})
    ctx.check(priced["status"] == "awaiting_payment",
              "цена закупки назначена", priced["status"])
    fresh = ctx.get(f"/api/v2/orders/{order['id']}", receiver)
    paid = ctx.post(f"/api/v2/orders/{order['id']}/payments", receiver, body={
        "kind": "advance", "amount": fresh["totals"]["advance_required"],
        "method": "cash", "purpose": "Аванс (materials)",
    })
    ctx.check(paid["status"] == "awaiting_materials",
              "после аванса заказ ожидает материалы", paid["status"])
    received = ctx.post(f"/api/v2/purchase-requests/{request['id']}/receive",
                        storekeeper)
    ctx.check(received["status"] == "received",
              "закупка принята на склад", received["status"])

    # Создание заявки вручную по строке материала и её отмена.
    material_b = ctx.post("/api/v2/admin/materials", admin, body={
        "name": "Defense material B", "unit": "шт"})
    order_b = _cycle_order(ctx, receiver, material_b["id"])
    requests = ctx.get("/api/v2/purchase-requests", storekeeper)["items"]
    auto_b = next(r for r in requests
                  if r["material"] == "Defense material B"
                  and r["order_id"] == order_b["id"])
    ctx.post(f"/api/v2/purchase-requests/{auto_b['id']}/cancel", receiver)
    detail_b = ctx.get(f"/api/v2/orders/{order_b['id']}", receiver)
    om = next(m for m in detail_b["materials"] if m["name"] == "Defense material B")
    new_req = ctx.post("/api/v2/purchase-requests", receiver, body={
        "order_material_id": om["id"], "quantity": 2, "supplier": "Defense B",
    }, expected=(201, 200))
    ctx.check(new_req.get("status") == "created",
              "ручная заявка на закупку создана", new_req)
    cancelled = ctx.post(f"/api/v2/purchase-requests/{new_req['id']}/cancel",
                         receiver)
    ctx.check(cancelled.get("status") == "cancelled",
              "заявка на закупку отменена", cancelled.get("status"))

    # Новая номенклатура через заявку.
    created_new = ctx.post("/api/v2/purchase-requests/new", receiver, body={
        "order_id": order_b["id"],
        "name": "Defense material C",
        "unit": "м",
        "quantity": 1,
        "supplier": "Defense C",
    }, expected=(201, 200))
    ctx.check(created_new.get("status") == "created",
              "заявка на новую номенклатуру создана", created_new.get("status"))

    # Склад: приход, корректировка, журнал, карточка материала.
    added = ctx.post(f"/api/v2/materials/{material['id']}/add", storekeeper,
                     body={"quantity": 5, "basis": "Defense приход"})
    ctx.check(float(added["stock_qty"]) >= 5,
              "приход материала увеличил остаток", added["stock_qty"])
    adjusted = ctx.post(f"/api/v2/materials/{material['id']}/adjust", storekeeper,
                        body={"delta": 1, "basis": "Defense корректировка"})
    ctx.check(float(adjusted["stock_qty"]) >= 6,
              "корректировка остатка выполнена", adjusted["stock_qty"])
    journal = ctx.get(f"/api/v2/materials/journal?material_id={material['id']}",
                      storekeeper)["items"]
    ctx.check(len(journal) >= 2, "журнал складских движений содержит операции",
              len(journal))
    materials = ctx.get("/api/v2/materials", storekeeper)["items"]
    ctx.check(any(m["id"] == material["id"] for m in materials),
              "список материалов доступен кладовщику")
    adm_materials = ctx.get("/api/v2/admin/materials", admin)["items"]
    ctx.check(any(m["id"] == material["id"] for m in adm_materials),
              "административный список материалов доступен")
    updated = ctx.patch(f"/api/v2/admin/materials/{material['id']}", admin,
                        body={"name": "Defense material A2", "price": 130})
    ctx.check(updated["name"] == "Defense material A2"
              and float(updated["price"]) == 130,
              "карточка материала изменена")
