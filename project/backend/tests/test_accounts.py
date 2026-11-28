"""Аккаунты: проверка анкеты, пароль, телефон. База данных не нужна."""
import pytest

from app.services import accounts
from app.services.errors import ValidationFailed


def form(**over):
    d = dict(full_name="Кузьмина Ольга", birth_date="1990-11-02", gender="Ж", region="Москва", phone="89255550011",
             email="olga@example.ru", dtype="deaf", disability_group=3, group_valid_until="2027-09-30", comm="vibration",
             help=["sign"], equipment="", notes="", companion=False, password="Passw0rdX", password_repeat="Passw0rdX",
             consent_pd=True, consent_emias=False)
    d.update(over)
    return d


def test_phone_formats():
    for raw in ("89255550011", "+7 (925) 555-00-11", "8 925 555 00 11", "9255550011", "7-925-555-00-11"):
        assert accounts.normalize_phone(raw) == "79255550011"
    for bad in ("", "12345", "+1 202 555 0100", "892555500112"):
        with pytest.raises(ValidationFailed):
            accounts.normalize_phone(bad)
    assert accounts.format_phone("79255550011") == "+7 (925) 555-00-11"


def test_password_hash_roundtrip():
    h = accounts.hash_password("Passw0rdX")
    assert h.startswith("scrypt$") and "Passw0rdX" not in h
    assert accounts.verify_password("Passw0rdX", h)
    assert not accounts.verify_password("passw0rdx", h)
    assert not accounts.verify_password("Passw0rdX", "мусор")
    assert accounts.hash_password("Passw0rdX") != h          # соль разная


def test_valid_form_is_cleaned():
    d = accounts.validate_registration(form(help=["boarding", "sign", "sign"], full_name="  Смирнов   Пётр Ильич "))
    assert (d["last_name"], d["first_name"], d["middle_name"]) == ("Смирнов", "Пётр", "Ильич")
    assert d["login"] == "79255550011" and d["phone"] == "+7 (925) 555-00-11"
    assert d["help"] == ["ambulift", "sign"]                  # boarding в приложении = ambulift в базе
    assert d["group"] == 3 and str(d["valid_until"]) == "2027-09-30"
    assert d["flight"] == 1 and d["start"] == "aex_S"


def test_group_optional_and_unlimited():
    d = accounts.validate_registration(form(disability_group="", group_valid_until="2027-01-01"))
    assert d["group"] is None and d["valid_until"] is None   # без группы срок не нужен
    d = accounts.validate_registration(form(disability_group="2", group_valid_until=""))
    assert d["group"] == 2 and d["valid_until"] is None      # бессрочно


@pytest.mark.parametrize("field,value", [
    ("full_name", "Ольга"), ("full_name", "Ольга 123"), ("birth_date", "2090-01-01"), ("birth_date", "вчера"),
    ("gender", ""), ("phone", "123"), ("email", "не почта"), ("region", ""), ("dtype", "робот"),
    ("disability_group", 7), ("comm", "голубь"), ("help", ["телепортация"]),
    ("password", "short1"), ("password", "onlyletters"), ("password", "12345678"),
    ("password_repeat", "Другой123"), ("consent_pd", False),
])
def test_invalid_fields_rejected(field, value):
    with pytest.raises(ValidationFailed) as e:
        accounts.validate_registration(form(**{field: value}))
    assert str(e.value).startswith("Проверьте форму")


def test_all_errors_reported_together():
    with pytest.raises(ValidationFailed) as e:
        accounts.validate_registration({})
    msg = str(e.value)
    for part in ("фамилию и имя", "дату рождения", "выберите пол", "телефон", "регион", "особенности", "пароль", "согласия"):
        assert part in msg


def test_profile_rows_format():
    import datetime as dt
    row = dict(account_id=1, passenger_id=5018, card_code="OVZ-0005018", last_name="Смирнов", first_name="Пётр",
               middle_name="Ильич", gender="М", birth_date=dt.date(1956, 3, 21), phone="+7 (903) 555-12-34",
               email="smirnov@example.ru", region="Санкт-Петербург", category_code="blind", category_name="x",
               disability_group=1, group_valid_until=dt.date(2028, 3, 1), data_source="Вручную", notify_channel="voice",
               channel_name="Голосом", help_codes=["ambulift", "escort"], equipment="Собака-проводник",
               has_companion=False, notes=None, consent_emias=True,
               created_at=dt.datetime(2026, 11, 17, 0, 41, tzinfo=dt.timezone(dt.timedelta(hours=3))),
               demo_flight=2, demo_start="B_ent")
    out = accounts.profile_from_row(row)
    rows = {k: v for k, _l, v in out["public"]["rows"]}
    assert rows["name"] == "Смирнов Пётр Ильич" and rows["birth"] == "21.03.1956"
    assert rows["disability"] == "1 группа, до 01.03.2028" and rows["channel"] == "Голосом"
    assert rows["help"] == "Помощь при посадке (амбулифт), Сопровождение по аэропорту"
    assert rows["emias"] == "разрешено" and rows["companion"] == "нет" and rows["created"] == "17.11.2026 00:41"
    assert out["app"]["name"] == "Пётр Смирнов" and out["app"]["help"] == ["boarding", "escort"]
    assert out["app"]["flight"] == 2 and out["app"]["start"] == "B_ent"
