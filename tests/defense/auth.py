# -*- coding: utf-8 -*-
"""Авторизация, активация и сброс пароля."""


def run(ctx):
    ctx.begin("auth")
    users = [
        ("receiver1", "receiver123", "receiver"),
        ("cutter1", "cutter123", "cutter"),
        ("seamstress1", "seamstress123", "seamstress"),
        ("storekeeper1", "storekeeper123", "storekeeper"),
        ("admin1", "admin123", "admin"),
        ("+79990000001", "client123", "client"),
    ]
    for login_name, password, role in users:
        token, account = ctx.login(login_name, password, role)
        ctx.check(role in account.get("roles", []),
                  f"вход {login_name} и активная роль {role}", account.get("roles"))
        me = ctx.get("/api/v2/auth/me", token)["account"]
        ctx.check(me.get("id") == account.get("id"),
                  f"/auth/me совпадает с аккаунтом {login_name}")

    # Выход отзывает именно эту сессию.
    tmp, _ = ctx.login("receiver2", "receiver123")
    ctx.post("/api/v2/auth/logout", token=tmp)
    ctx.expect_error(401, "GET", "/api/v2/auth/me", token=tmp)
    ctx.check(True, "logout отзывает токен")

    # Активация заранее созданного неактивированного клиента.
    ctx.expect_error(403, "POST", "/api/v2/auth/login",
                     body={"login": "+79990000003", "password": "client123"})
    code = ctx.post("/api/v2/auth/activation/request",
                    body={"phone": "+79990000003"})
    ctx.check(bool(code.get("debug_code")), "запрос активации возвращает debug-код",
              code)
    session = ctx.post("/api/v2/auth/activation/confirm", body={
        "phone": "+79990000003",
        "code": code["debug_code"],
        "password": "client3pass",
    })
    ctx.check(bool(session.get("token")),
              "активация клиента +79990000003 выдаёт сессию")
    ctx.check("client" in session["account"].get("roles", []),
              "активированный аккаунт имеет роль client")

    # Сброс пароля этого же клиента.
    reset = ctx.post("/api/v2/auth/password-reset/request",
                     body={"phone": "+79990000003"})
    ctx.check(bool(reset.get("debug_code")),
              "запрос сброса пароля возвращает debug-код", reset)
    ctx.post("/api/v2/auth/password-reset/confirm", body={
        "phone": "+79990000003",
        "code": reset["debug_code"],
        "password": "client3pass2",
    })
    token3, _ = ctx.login("+79990000003", "client3pass2")
    ctx.check(bool(token3), "вход клиента с новым паролем")
