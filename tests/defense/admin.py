# -*- coding: utf-8 -*-
"""Администрирование: сотрудники, роли, карточки, графики, шаблоны, отчёты."""
import datetime


def _date(days):
    return (datetime.date.today() + datetime.timedelta(days=days)).isoformat()


def run(ctx):
    ctx.begin("admin")
    admin = ctx.state["admin"]

    # Сотрудник: создание и изменение.
    employee = ctx.post("/api/v2/admin/employees", admin, body={
        "last_name": "Защита",
        "first_name": "Тестовый",
        "patronymic": "Сотрудник",
        "phone": "+79995550001",
        "email": "defense.employee@atelier.test",
        "login": "defense_employee",
        "password": "defense123",
        "role": "cutter",
    })
    ctx.state["defense_employee"] = employee["id"]
    ctx.check(employee.get("role") == "cutter",
              "сотрудник создан администратором", employee)
    updated = ctx.patch(f"/api/v2/admin/employees/{employee['id']}", admin,
                        body={"patronymic": "Проверочный",
                              "reason": "Проверка обновления"})
    ctx.check(updated.get("id") == employee["id"],
              "карточка сотрудника изменена")
    employees = ctx.get("/api/v2/admin/employees", admin)["items"]
    ctx.check(any(e["login"] == "defense_employee" for e in employees),
              "новый сотрудник виден в списке")

    # Роли.
    roles = ctx.get("/api/v2/admin/roles", admin)["items"]
    ctx.check(any(r["code"] == "storekeeper" for r in roles),
              "справочник ролей доступен")
    old_role = next(r for r in roles if r["code"] == "storekeeper")["name"]
    renamed = ctx.patch("/api/v2/admin/roles/storekeeper", admin,
                        body={"name": "Кладовщик-защита"})
    ctx.check(renamed["name"] == "Кладовщик-защита",
              "название роли изменено", renamed)
    ctx.patch("/api/v2/admin/roles/storekeeper", admin,
              body={"name": old_role})

    # Карточка услуги.
    card = ctx.post("/api/v2/admin/cards", admin, body={
        "code": "defense_service",
        "kind": "service",
        "name": "Defense service",
        "category": "Проверка",
        "approx_work_price": 100,
        "duration_days": 1,
        "requires_measurement": False,
        "active": True,
    })
    ctx.state["defense_card"] = card["id"]
    ctx.check(card["code"] == "defense_service",
              "карточка услуги создана", card)
    changed = ctx.put(f"/api/v2/admin/cards/{card['id']}", admin, body={
        "name": "Defense service updated",
        "approx_work_price": 150,
        "active": True,
    })
    ctx.check(changed["name"] == "Defense service updated",
              "карточка услуги изменена", changed.get("name"))
    cards = ctx.get("/api/v2/admin/cards", admin)["items"]
    ctx.check(any(c["id"] == card["id"] for c in cards),
              "карточка видна в административном списке")

    # График закройщика и генерация слотов.
    employee2 = "00000000-0000-0000-0000-000000000204"
    schedule = ctx.post("/api/v2/admin/schedules", admin, body={
        "employee_id": employee2,
        "weekday": 7,
        "start_time": "10:00",
        "end_time": "11:00",
        "slot_minutes": 60,
        "valid_from": _date(1),
        "valid_to": _date(15),
        "generate_slots": True,
    })
    ctx.check(schedule["id"] and schedule.get("slots_created", 0) > 0,
              "график создан вместе со слотами", schedule)
    generated = ctx.post(f"/api/v2/admin/schedules/{schedule['id']}/generate",
                         admin, body={"from": _date(16), "to": _date(29)})
    ctx.check("created" in generated,
              "повторная генерация слотов выполнена", generated)
    schedules = ctx.get("/api/v2/admin/schedules", admin)["items"]
    ctx.check(any(s["id"] == schedule["id"] for s in schedules),
              "график виден в списке")

    # Шаблон уведомления.
    templates = ctx.get("/api/v2/admin/notification-templates", admin)["items"]
    template = next(t for t in templates if not t.get("is_manual", False))
    changed_tpl = ctx.patch(
        f"/api/v2/admin/notification-templates/{template['id']}", admin,
        body={"title_template": "Defense: " + template["title_template"]})
    ctx.check(changed_tpl["title_template"].startswith("Defense:"),
              "шаблон уведомления изменён", changed_tpl.get("title_template"))

    # Отчёты и дашборд.
    dashboard = ctx.get("/api/v2/dashboard", admin)
    ctx.check("orders_by_status" in dashboard, "дашборд администратора доступен")
    summary = ctx.get("/api/v2/reports/summary", admin)
    ctx.check("orders_by_status" in summary and "debt_total" in summary,
              "сводный отчёт за период доступен")
    csv = ctx.get("/api/v2/reports/orders.csv", admin, raw=True)
    ctx.check(csv.startswith(b"\xef\xbb\xbf") or b";" in csv[:300],
              "CSV-выгрузка заказов сформирована", csv[:80])
