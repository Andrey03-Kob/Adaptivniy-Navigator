"""Регистрация и вход через REST API в настоящей базе PostgreSQL.
Если база не запущена, проверки пропускаются. Созданные тестовые пассажиры удаляются после теста."""
import random

import pytest
from fastapi.testclient import TestClient

from app import db
from app.main import app

pytestmark = pytest.mark.skipif(not db.is_available(), reason="PostgreSQL не запущен (папка db)")
client = TestClient(app)


@pytest.fixture
def phone():
    p = "8999" + "".join(random.choice("0123456789") for _ in range(7))
    yield p
    with db.session() as conn:      # убираем за собой: удаление паспорта каскадом удаляет карту, аккаунт и сессии
        conn.execute("DELETE FROM passengers WHERE phone = %s", (f"+7 ({p[1:4]}) {p[4:7]}-{p[7:9]}-{p[9:11]}",))


def reg(phone, **over):
    d = dict(full_name="Тестова Анна Ивановна", birth_date="1985-05-17", gender="Ж", region="Москва", phone=phone,
             email="anna@example.ru", dtype="wheelchair", disability_group=2, group_valid_until="2027-12-31",
             comm="text", help=["escort", "boarding"], equipment="Электроколяска", companion=True,
             password="Parol2026", password_repeat="Parol2026", consent_pd=True, consent_emias=True,
             flight=2, start="B_ent")
    d.update(over)
    return client.post("/api/auth/register", json=d)


def auth(token):
    return {"Authorization": f"Bearer {token}"}


def test_register_login_me_logout(phone):
    r = reg(phone)
    assert r.status_code == 201, r.json()
    body = r.json()
    token, prof, st = body["token"], body["profile"], body["state"]
    assert prof["code"].startswith("OVZ-") and len(prof["code"]) == 11
    rows = {k: v for k, _l, v in prof["rows"]}
    assert rows["name"] == "Тестова Анна Ивановна" and rows["disability"] == "2 группа, до 31.12.2027"
    assert rows["emias"] == "разрешено" and rows["companion"] == "есть"
    # приложение переключилось на нового пассажира, маршрут построен, пришло приветственное уведомление
    assert st["current"] == prof["code"] and st["p"]["dtype"] == "wheelchair" and st["p"]["start"] == "B_ent"
    assert st["flight"]["id"] == 2 and st["nav"]["route"] and st["notes"][0]["kind"] == "info"

    # профиль по токену
    me = client.get("/api/auth/me", headers=auth(token))
    assert me.status_code == 200 and me.json()["profile"]["code"] == prof["code"]
    # вход по телефону в другом написании + пароль
    other = "+7 (%s) %s-%s-%s" % (phone[1:4], phone[4:7], phone[7:9], phone[9:11])
    lg = client.post("/api/auth/login", json={"phone": other, "password": "Parol2026"})
    assert lg.status_code == 200 and lg.json()["token"] != token
    # выход закрывает сессию
    assert client.post("/api/auth/logout", headers=auth(token)).json()["ok"]
    assert client.get("/api/auth/me", headers=auth(token)).status_code == 401
    # хеш пароля в базе, сам пароль — нет
    with db.session() as conn:
        h = conn.execute("SELECT password_hash FROM accounts WHERE login = %s", ("7" + phone[1:],)).fetchone()["password_hash"]
    assert h.startswith("scrypt$") and "Parol2026" not in h


def test_duplicate_phone_and_wrong_password(phone):
    assert reg(phone).status_code == 201
    dup = reg(phone, full_name="Другой Человек")
    assert dup.status_code == 409 and "уже зарегистрирован" in dup.json()["detail"]
    bad = client.post("/api/auth/login", json={"phone": phone, "password": "Neverno123"})
    assert bad.status_code == 401
    assert client.post("/api/auth/login", json={"phone": "89000000000", "password": "Parol2026"}).status_code == 401


def test_bad_form_saves_nothing(phone):
    r = reg(phone, password="short", consent_pd=False)
    assert r.status_code == 400 and "Проверьте форму" in r.json()["detail"]
    assert client.post("/api/auth/login", json={"phone": phone, "password": "short"}).status_code == 401


def test_me_without_token():
    assert client.get("/api/auth/me").status_code == 401
    assert client.get("/api/auth/me", headers=auth("мусор")).status_code == 401


def test_staff_can_scan_card_from_database(phone):
    code = reg(phone).json()["profile"]["code"]
    from app.services.store import store
    with store.lock:
        store.passengers.pop(code)                       # как после перезапуска сервера
    st = client.post("/api/staff/scan", json={"code": code}).json()["state"]
    assert st["card"]["name"] == "Анна Тестова" and st["card"]["dtype"] == "На кресле-коляске"
    assert client.get(f"/api/passengers/{code}/qr.svg").status_code == 200
    # тестовый пассажир из сгенерированных данных (аккаунта у него нет) тоже находится по карте
    st = client.post("/api/staff/scan", json={"code": "OVZ-0000005"}).json()["state"]
    assert st["card"].get("name") and "error" not in st["card"]


def test_options():
    o = client.get("/api/registration/options").json()
    assert {c["id"] for c in o["categories"]} == {"blind", "deaf", "wheelchair", "elderly", "cognitive"}
    assert "Москва" in o["regions"] and len(o["help"]) == 6


def test_each_browser_has_its_own_state(phone):
    """Вход одного человека не должен менять то, что видит другой посетитель."""
    a, b = {"X-Client-Id": "browser-a"}, {"X-Client-Id": "browser-b"}
    code = reg_as(phone, a)
    assert client.get("/api/state", headers=a).json()["current"] == code
    assert client.get("/api/state", headers=b).json()["current"] == "OVZ-DEMO01"      # аноним видит демо-пассажира
    st = client.get("/api/state", headers=b).json()
    assert all(q["code"] != code for q in st["passengers"])                            # чужого кабинета в списке нет
    # выход возвращает к демо-пассажиру только у вышедшего
    tok = client.post("/api/auth/login", json={"phone": phone, "password": "Parol2026"}, headers=b).json()["token"]
    assert client.get("/api/state", headers=b).json()["current"] == code
    client.post("/api/auth/logout", headers={**b, **auth(tok)})
    assert client.get("/api/state", headers=b).json()["current"] == "OVZ-DEMO01"
    assert client.get("/api/state", headers=a).json()["current"] == code


def reg_as(phone, headers):
    d = dict(full_name="Тестова Анна", birth_date="1985-05-17", gender="Ж", region="Москва", phone=phone, dtype="elderly",
             comm="text", password="Parol2026", consent_pd=True)
    r = client.post("/api/auth/register", json=d, headers=headers)
    assert r.status_code == 201, r.json()
    return r.json()["profile"]["code"]
