# -*- coding: utf-8 -*-
"""Каталог, сотрудники, клиенты."""


def run(ctx):
    ctx.begin("directory")
    receiver = ctx.state["receiver"]
    catalog = ctx.get("/api/v2/catalog")["items"]
    ctx.check(len(catalog) >= 7, "публичный каталог содержит изделия и услуги",
              len(catalog))
    dress = next((x for x in catalog if x.get("code") == "garment_dress"), None)
    ctx.check(dress is not None and dress.get("requires_measurement") is True,
              "платье требует замер")
    detail = ctx.get(f"/api/v2/catalog/{dress['id']}")
    ctx.check(detail.get("id") == dress["id"] and "fields" in detail,
              "карточка каталога доступна по id")

    staff = ctx.get("/api/v2/staff", receiver)["items"]
    ctx.check(len(staff) >= 10 and "roles" in staff[0],
              "справочник сотрудников доступен приёмщику")

    clients = ctx.get("/api/v2/clients", receiver)["items"]
    ctx.check(len(clients) >= 4, "приёмщик видит клиентов")
    created = ctx.post("/api/v2/clients", receiver, body={
        "last_name": "Аудит",
        "first_name": "Клиент",
        "patronymic": "Тестович",
        "phone": "+79990000077",
        "email": "audit.client@example.test",
        "consent_pd": True,
    })
    ctx.state["audit_client_phone"] = "+79990000077"
    ctx.check(created["client"]["phone"] == "+79990000077",
              "клиент создан с телефоном", created["client"])
    ctx.check(created["client"]["consent_pd"] is True,
              "согласие на обработку ПДн сохранено")
    found = ctx.get("/api/v2/clients?query=79990000077", receiver)["items"]
    ctx.check(any(x["phone"] == "+79990000077" for x in found),
              "поиск клиента по телефону")
