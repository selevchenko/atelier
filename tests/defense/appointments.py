# -*- coding: utf-8 -*-
"""Замер, записи, перенос, неявка, примерка и завершение примерки."""
import uuid

from harness import sql


def _appointment(detail, status="booked"):
    rows = [a for a in detail.get("appointments", []) if a.get("status") == status]
    return rows[-1] if rows else None


def _free_slot(ctx, receiver, order_id, kind, cutter_id="00000000-0000-0000-0000-000000000203"):
    data = ctx.get(f"/api/v2/slots?order_id={order_id}&kind={kind}", receiver)
    return next((s for s in data["items"] if s.get("cutter_id") == cutter_id), None)


def run(ctx):
    ctx.begin("appointments")
    receiver = ctx.state["receiver"]
    cutter = ctx.state["cutter"]
    client_token, _ = ctx.login("+79990000003", "client3pass2")
    client2 = "00000000-0000-0000-0000-000000000103"
    dress = "00000000-0000-0000-0000-000000000501"

    order = ctx.post("/api/v2/orders", receiver, body={
        "client_id": client2,
        "cutter_id": "00000000-0000-0000-0000-000000000203",
        "garment_card_id": dress,
        "services": [],
        "extra_materials": [],
    }, key="def-garment-" + uuid.uuid4().hex[:8])
    oid = order["id"]
    ctx.state["garment_order"] = oid
    paid = ctx.post(f"/api/v2/orders/{oid}/payments", receiver, body={
        "kind": "advance", "amount": order["totals"]["advance_required"],
        "method": "cash", "purpose": "Аванс (garment)",
    })
    ctx.check(paid["status"] == "awaiting_measurement",
              "платье после аванса ожидает замера", paid["status"])
    ctx.check(paid["requires_measurement"] is True,
              "заказ на платье требует замера")

    slots = ctx.get(f"/api/v2/slots?order_id={oid}&kind=measurement", receiver)
    ctx.check(len(slots["items"]) > 0, "свободные слоты замера доступны",
              len(slots["items"]))
    slot1 = _free_slot(ctx, receiver, oid, "measurement")
    ctx.check(slot1 is not None, "есть слот закройщика cutter1")
    if slot1 is None:
        return

    detail = ctx.post("/api/v2/appointments", receiver, body={
        "order_id": oid, "slot_id": slot1["id"], "kind": "measurement"})
    appt = _appointment(detail, "booked")
    ctx.check(appt is not None, "запись на замер создана")
    canceled = ctx.post(f"/api/v2/appointments/{appt['id']}/cancel", receiver,
                        body={"reason": "Проверка отмены записи"})
    ctx.check(_appointment(canceled, "cancelled") is not None,
              "запись на замер отменена приёмщиком")
    appts = ctx.get("/api/v2/appointments?status=booked", receiver)["items"]
    ctx.check(any(a.get("order_id") == oid for a in appts) or
              any(a.get("order_id") == oid for a in
                  ctx.get("/api/v2/appointments", receiver)["items"]),
              "список записей доступен")

    slot2 = _free_slot(ctx, receiver, oid, "measurement")
    detail = ctx.post("/api/v2/appointments", receiver, body={
        "order_id": oid, "slot_id": slot2["id"], "kind": "measurement"})
    appt2 = _appointment(detail)
    ctx.check(appt2 is not None, "повторная запись на замер создана")
    noshow = ctx.post(f"/api/v2/appointments/{appt2['id']}/no-show", receiver)
    ctx.check(_appointment(noshow, "no_show") is not None,
              "неявка на замер зафиксирована")

    slot3 = _free_slot(ctx, receiver, oid, "measurement")
    detail = ctx.post("/api/v2/appointments", receiver, body={
        "order_id": oid, "slot_id": slot3["id"], "kind": "measurement"})
    appt3 = _appointment(detail)
    ctx.check(appt3 is not None, "запись на замер после неявки создана")
    slot4 = _free_slot(ctx, receiver, oid, "measurement")
    ctx.check(slot4 is not None and slot4["id"] != slot3["id"],
              "есть второй слот для переноса")
    moved = ctx.post(f"/api/v2/appointments/{appt3['id']}/reschedule",
                     client_token, body={"slot_id": slot4["id"]})
    # После переноса активной становится новая запись на slot4.
    appt4 = _appointment(moved)
    ctx.check(appt4 is not None and appt4["slot_id"] == slot4["id"],
              "запись перенесена на новый слот")

    detail = ctx.get(f"/api/v2/orders/{oid}", cutter)
    fields = detail["measurements"]["fields"]
    values = {f["id"]: {"value_num": 80 + i} for i, f in enumerate(fields)}
    measured = ctx.post(f"/api/v2/orders/{oid}/measurements", cutter, body={
        "values": values, "note": "Замер defense"})
    ctx.check(measured["status"] == "in_progress",
              "после замера заказ передан в работу", measured["status"])
    ctx.check(any(a.get("status") == "completed" and
                  a.get("slot_id") == slot4["id"]
                  for a in measured["appointments"]
                  if a.get("kind") == "measurement"),
              "запись на замер закрыта")

    # Примерка: действие, запись, завершение, проверка и готовность.
    fit = ctx.post(f"/api/v2/orders/{oid}/actions", cutter,
                   body={"action": "fitting", "comment": "Defense fitting"})
    ctx.check(fit["status"] == "awaiting_fitting",
              "заказ ожидает примерки", fit["status"])
    fit_slot = _free_slot(ctx, receiver, oid, "fitting")
    ctx.check(fit_slot is not None, "свободный слот примерки доступен")
    booked = ctx.post("/api/v2/appointments", receiver, body={
        "order_id": oid, "slot_id": fit_slot["id"], "kind": "fitting"})
    fit_appt = _appointment(booked, "booked")
    ctx.check(fit_appt is not None, "запись на примерку создана")
    completed = ctx.post(f"/api/v2/appointments/{fit_appt['id']}/complete", cutter)
    ctx.check(_appointment(completed, "completed") is not None,
              "примерка завершена закройщиком")
    ctx.post(f"/api/v2/orders/{oid}/actions", cutter,
             body={"action": "quality_check", "comment": "Defense QC"})
    ready = ctx.post(f"/api/v2/orders/{oid}/actions", cutter,
                     body={"action": "ready", "comment": "Defense ready"})
    ctx.check(ready["status"] == "ready",
              "после примерки и проверки заказ готов", ready["status"])


    # Границы дат записи: не в прошлом и не дальше месяца вперёд.
    date_order = ctx.post("/api/v2/orders", receiver, body={
        "client_id": client2,
        "cutter_id": "00000000-0000-0000-0000-000000000203",
        "garment_card_id": dress,
        "services": [],
        "extra_materials": [],
    }, key="def-date-" + uuid.uuid4().hex[:8])
    date_oid = date_order["id"]
    ctx.post(f"/api/v2/orders/{date_oid}/payments", receiver, body={
        "kind": "advance", "amount": date_order["totals"]["advance_required"],
        "method": "cash", "purpose": "Аванс (date limits)",
    })
    cutter_id = "00000000-0000-0000-0000-000000000203"
    far_id = sql("INSERT INTO atelier.appointment_slot "
                 "(cutter_id, starts_at, ends_at, status) VALUES "
                 f"('{cutter_id}', '2126-01-15 10:00+03', '2126-01-15 11:00+03', 'free') "
                 "RETURNING id::text")
    past_id = sql("INSERT INTO atelier.appointment_slot "
                  "(cutter_id, starts_at, ends_at, status) VALUES "
                  f"('{cutter_id}', '2020-01-15 10:00+03', '2020-01-15 11:00+03', 'free') "
                  "RETURNING id::text")
    available = ctx.get(
        f"/api/v2/slots?order_id={date_oid}&kind=measurement", receiver)["items"]
    available_ids = {x["id"] for x in available}
    ctx.check(far_id not in available_ids and past_id not in available_ids,
              "слоты вне диапазона «сегодня … +1 месяц» не показываются")
    far_err = ctx.expect_error(422, "POST", "/api/v2/appointments", receiver,
                               body={"order_id": date_oid, "slot_id": far_id,
                                     "kind": "measurement"})
    ctx.check("Запись возможна" in str(far_err.body),
              "бронь на 2126 год отклонена с указанием допустимого диапазона",
              far_err.body)
    ctx.expect_error(422, "POST", "/api/v2/appointments", receiver,
                     body={"order_id": date_oid, "slot_id": past_id,
                           "kind": "measurement"})
    ctx.check(True, "бронь на прошлую дату отклонена")
