"""Личные кабинеты пассажиров: регистрация, вход, сессии.

Все данные лежат в PostgreSQL (папка db/, файл sql/05_accounts.sql):
  passengers + digital_cards + passenger_help   – цифровой паспорт и карта
  accounts                                      – телефон (логин) и хеш пароля
  account_sessions                              – вошедшие устройства (сайт и приложение)

Пароль в базу не попадает: хранится только хеш scrypt с солью. Токен входа тоже: в базе лежит его SHA-256.
Сюда не импортируется FastAPI, поэтому логику можно проверять отдельно от веб-сервера.
"""
import hashlib
import hmac
import re
import secrets
import time
from datetime import date, datetime
from zoneinfo import ZoneInfo

from .. import db
from ..config import now, settings
from ..data.categories import COMM_MODES, DISABILITIES, HELP_OPTIONS
from ..data.terminals import STARTS
from .errors import Conflict, TooManyAttempts, Unauthorized, ValidationFailed

# в приложении помощь при посадке называется boarding, в базе (таблица help_types) – ambulift
HELP_TO_DB = {"boarding": "ambulift"}
HELP_FROM_DB = {v: k for k, v in HELP_TO_DB.items()}

REGIONS = ["Москва", "Московская область", "Санкт-Петербург", "Ленинградская область", "Республика Татарстан",
           "Краснодарский край", "Свердловская область", "Новосибирская область", "Нижегородская область",
           "Ростовская область", "Самарская область", "Республика Башкортостан", "Челябинская область",
           "Красноярский край", "Приморский край", "Другой регион России", "Иностранный гражданин"]

GROUP_NAMES = {1: "1 группа", 2: "2 группа", 3: "3 группа"}

_NAME_PART = re.compile(r"[^\W\d_]+(?:[-'][^\W\d_]+)*")
_EMAIL = re.compile(r"[^@\s]+@[^@\s]+\.[^@\s]+")

# ------------------------------------------------------------------ пароль

_SCRYPT_N, _SCRYPT_R, _SCRYPT_P = 2 ** 14, 8, 1
_SCRYPT_MEM = 64 * 1024 * 1024


def hash_password(password: str) -> str:
    salt = secrets.token_bytes(16)
    h = hashlib.scrypt(password.encode(), salt=salt, n=_SCRYPT_N, r=_SCRYPT_R, p=_SCRYPT_P, maxmem=_SCRYPT_MEM, dklen=32)
    return f"scrypt${_SCRYPT_N}${_SCRYPT_R}${_SCRYPT_P}${salt.hex()}${h.hex()}"


def verify_password(password: str, stored: str) -> bool:
    try:
        scheme, n, r, p, salt, expected = stored.split("$")
        if scheme != "scrypt":
            return False
        h = hashlib.scrypt(password.encode(), salt=bytes.fromhex(salt), n=int(n), r=int(r), p=int(p),
                           maxmem=_SCRYPT_MEM, dklen=len(expected) // 2)
        return hmac.compare_digest(h.hex(), expected)
    except (ValueError, TypeError):
        return False


_DUMMY_HASH = hash_password("dummy-password-for-timing")     # чтобы вход по несуществующему телефону шел столько же времени


def token_hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


# ------------------------------------------------------------------ телефон

def normalize_phone(raw) -> str:
    """'8 (925) 555-00-11', '+7 925 555 00 11' и '9255550011' → '79255550011'."""
    digits = re.sub(r"\D", "", str(raw or ""))
    if len(digits) == 10 and digits[0] == "9":
        digits = "7" + digits
    elif len(digits) == 11 and digits[0] in "78":
        digits = "7" + digits[1:]
    if not re.fullmatch(r"7\d{10}", digits):
        raise ValidationFailed("Введите телефон полностью, например 8 925 555-00-11.")
    return digits


def format_phone(login: str) -> str:
    return f"+7 ({login[1:4]}) {login[4:7]}-{login[7:9]}-{login[9:11]}"


# ------------------------------------------------------------------ проверка анкеты

def _text(d, key, limit):
    v = str(d.get(key) or "").strip()
    return v[:limit + 1]


def _date(raw):
    try:
        return date.fromisoformat(str(raw).strip())
    except ValueError:
        return None


def validate_registration(d: dict) -> dict:
    """Проверяет анкету и возвращает чистые значения. При ошибках – одно сообщение со списком."""
    errors = []

    parts = str(d.get("full_name") or "").split()
    if len(parts) < 2 or not all(_NAME_PART.fullmatch(x) and len(x) <= 60 for x in parts):
        errors.append("укажите фамилию и имя (отчество по желанию) буквами")
        parts = ["", ""]
    last, first, middle = parts[0], parts[1], " ".join(parts[2:])
    if len(middle) > 60:
        errors.append("отчество слишком длинное")

    birth = _date(d.get("birth_date"))
    if birth is None or birth <= date(1900, 1, 1) or birth > now().date():
        errors.append("проверьте дату рождения")

    gender = str(d.get("gender") or "").strip().upper()
    if gender not in ("М", "Ж"):
        errors.append("выберите пол")

    login = None
    try:
        login = normalize_phone(d.get("phone"))
    except ValidationFailed as e:
        errors.append(str(e).rstrip("."))

    email = _text(d, "email", 120)
    if email and (len(email) > 120 or not _EMAIL.fullmatch(email)):
        errors.append("проверьте адрес почты")

    region = _text(d, "region", 60)
    if not region or len(region) > 60:
        errors.append("выберите регион")

    category = d.get("dtype")
    if category not in DISABILITIES:
        errors.append("выберите особенности передвижения или восприятия")

    group = d.get("disability_group")
    if group in (None, "", 0, "0"):
        group = None
    else:
        try:
            group = int(group)
        except (TypeError, ValueError):
            group = 0
        if group not in GROUP_NAMES:
            errors.append("группа инвалидности – 1, 2 или 3")
            group = None
    valid_until = None
    if group is not None and d.get("group_valid_until"):
        valid_until = _date(d.get("group_valid_until"))
        if valid_until is None or valid_until.year > 2100 or valid_until.year < 1990:
            errors.append("проверьте дату, до которой установлена инвалидность")
            valid_until = None

    comm = d.get("comm")
    if comm not in COMM_MODES:
        errors.append("выберите, как сообщать об изменениях рейса")

    help_in = d.get("help") or []
    if not isinstance(help_in, list) or any(h not in HELP_OPTIONS for h in help_in):
        errors.append("неизвестный вид помощи")
        help_in = []
    help_codes = sorted({HELP_TO_DB.get(h, h) for h in help_in})

    equipment, notes = _text(d, "equipment", 200), _text(d, "notes", 300)
    if len(equipment) > 200:
        errors.append("средства реабилитации: не больше 200 символов")
    if len(notes) > 300:
        errors.append("примечание: не больше 300 символов")

    password = str(d.get("password") or "")
    if len(password) < 8 or len(password) > 128 or not re.search(r"[^\W\d_]", password) or not re.search(r"\d", password):
        errors.append("пароль не короче 8 символов, с буквами и цифрами")
    elif d.get("password_repeat") is not None and d.get("password_repeat") != password:
        errors.append("пароли не совпадают")

    if d.get("consent_pd") is not True:
        errors.append("без согласия на обработку персональных данных зарегистрироваться нельзя (ФЗ-152)")

    flight = d.get("flight", 1)
    flight = flight if isinstance(flight, int) and 1 <= flight <= 5 else 1
    start = d.get("start") if d.get("start") in STARTS else "aex_S"

    if errors:
        raise ValidationFailed("Проверьте форму: " + "; ".join(errors) + ".")
    return dict(last_name=last, first_name=first, middle_name=middle, gender=gender, birth_date=birth, login=login,
                phone=format_phone(login), email=email, region=region, category=category, group=group,
                valid_until=valid_until, channel=comm, help=help_codes, equipment=equipment,
                companion=bool(d.get("companion")), notes=notes, consent_emias=bool(d.get("consent_emias")),
                password=password, flight=flight, start=start)


# ------------------------------------------------------------------ профиль из базы

def _fmt_date(d):
    return d.strftime("%d.%m.%Y") if d else ""


def _local(dt: datetime) -> datetime:
    return dt.astimezone(ZoneInfo(settings.timezone))


def disability_text(group, valid_until) -> str:
    if group is None:
        return "не установлена"
    return f"{GROUP_NAMES[group]}, " + (f"до {_fmt_date(valid_until)}" if valid_until else "бессрочно")


def profile_from_row(r: dict) -> dict:
    """Строка v_card_profile → два набора данных: для показа на сайте/в приложении и для хранилища приложения."""
    help_app = [HELP_FROM_DB.get(h, h) for h in (r["help_codes"] or [])]
    full = " ".join(x for x in (r["last_name"], r["first_name"], r["middle_name"]) if x)
    rows = [
        ["name", "ФИО", full],
        ["birth", "Дата рождения", _fmt_date(r["birth_date"])],
        ["phone", "Телефон", r["phone"]],
        ["email", "Почта", r["email"] or "–"],
        ["region", "Регион", r["region"]],
        ["category", "Особенности", DISABILITIES[r["category_code"]]["label"]],
        ["disability", "Инвалидность", disability_text(r["disability_group"], r["group_valid_until"])],
        ["source", "Источник сведений", r["data_source"] if r["disability_group"] else "–"],
        ["channel", "Уведомления", COMM_MODES[r["notify_channel"]]],
        ["help", "Нужная помощь", ", ".join(HELP_OPTIONS[h] for h in help_app if h in HELP_OPTIONS) or "не требуется"],
        ["equipment", "Средства реабилитации", r["equipment"] or "нет"],
        ["companion", "Сопровождающий", "есть" if r["has_companion"] else "нет"],
        ["emias", "Получать данные из ЕМИАС", "разрешено" if r["consent_emias"] else "не разрешено"],
        ["created", "Зарегистрирован", _local(r["created_at"]).strftime("%d.%m.%Y %H:%M")],
    ]
    public = dict(account_id=r["account_id"], passenger_id=r["passenger_id"], code=r["card_code"],
                  first_name=r["first_name"], full_name=full, category=r["category_code"],
                  category_label=DISABILITIES[r["category_code"]]["label"], rows=rows)
    app = dict(code=r["card_code"], name=f"{r['first_name']} {r['last_name']}", dtype=r["category_code"],
               help=[h for h in help_app if h in HELP_OPTIONS], comm=r["notify_channel"],
               equipment=r["equipment"] or "", companion=bool(r["has_companion"]), notes=r["notes"] or "",
               flight=r["demo_flight"], start=r["demo_start"] if r["demo_start"] in STARTS else "aex_S")
    return dict(public=public, app=app)


def _profile_by_account(conn, account_id):
    r = conn.execute("SELECT * FROM v_card_profile WHERE account_id = %s", (account_id,)).fetchone()
    return profile_from_row(r) if r else None


def profile_by_card(code: str):
    """Найти пассажира по коду цифровой карты (для сканирования сотрудником). Нет в базе → None."""
    with db.session() as conn:
        r = conn.execute("SELECT * FROM v_card_profile WHERE card_code = %s", (code,)).fetchone()
    return profile_from_row(r) if r else None


# ------------------------------------------------------------------ вход, регистрация, выход

_fails = {}                       # логин -> время неудачных попыток входа
MAX_FAILS, FAIL_WINDOW = 5, 600   # 5 попыток за 10 минут


def _check_throttle(login):
    recent = [t for t in _fails.get(login, []) if time.time() - t < FAIL_WINDOW]
    _fails[login] = recent
    if len(recent) >= MAX_FAILS:
        raise TooManyAttempts("Слишком много неверных попыток. Подождите 10 минут и попробуйте снова.")


def _open_session(conn, account_id) -> str:
    token = secrets.token_urlsafe(32)
    conn.execute("SELECT fn_open_session(%s::bigint, %s::char(64), %s::int)", (account_id, token_hash(token), settings.session_days))
    return token


def register(form: dict):
    """Создает паспорт, цифровую карту и аккаунт одной транзакцией. Возвращает (token, profile)."""
    d = validate_registration(form)
    pw_hash = hash_password(d["password"])
    psycopg = db.psycopg_module()
    with db.session() as conn:
        try:
            row = conn.execute(
                "SELECT fn_register_account(%s, %s, %s, %s, %s::date, %s, %s, %s, %s, %s, %s::smallint, %s::date, "
                "%s, %s::text[], %s, %s::boolean, %s, %s::boolean, %s, %s::smallint, %s) AS account_id",
                (d["last_name"], d["first_name"], d["middle_name"], d["gender"], d["birth_date"], d["login"], d["phone"],
                 d["email"], d["region"], d["category"], d["group"], d["valid_until"], d["channel"], d["help"],
                 d["equipment"], d["companion"], d["notes"], d["consent_emias"], pw_hash, d["flight"], d["start"])
            ).fetchone()
        except psycopg.errors.UniqueViolation as e:
            raise Conflict("Этот телефон уже зарегистрирован. Войдите с тем же паролем.") from e
        account_id = row["account_id"]
        token = _open_session(conn, account_id)
        profile = _profile_by_account(conn, account_id)
    return token, profile


def login(phone, password):
    """Вход по телефону и паролю. Возвращает (token, profile)."""
    try:
        login_ = normalize_phone(phone)
    except ValidationFailed:
        raise Unauthorized("Неверный телефон или пароль.")
    _check_throttle(login_)
    with db.session() as conn:
        acc = conn.execute("SELECT account_id, password_hash FROM accounts WHERE login = %s", (login_,)).fetchone()
        ok = verify_password(str(password or ""), acc["password_hash"] if acc else _DUMMY_HASH)
        if not acc or not ok:
            _fails.setdefault(login_, []).append(time.time())
            raise Unauthorized("Неверный телефон или пароль.")
        _fails.pop(login_, None)
        token = _open_session(conn, acc["account_id"])
        profile = _profile_by_account(conn, acc["account_id"])
    return token, profile


def me(token: str):
    """Профиль по токену входа. Неизвестный или просроченный токен → Unauthorized."""
    if not token:
        raise Unauthorized("Войдите в личный кабинет.")
    with db.session() as conn:
        row = conn.execute("SELECT fn_session_account(%s::char(64)) AS account_id", (token_hash(token),)).fetchone()
        profile = _profile_by_account(conn, row["account_id"]) if row and row["account_id"] else None
    if profile is None:
        raise Unauthorized("Сессия закончилась. Войдите снова.")
    return profile


def logout(token: str):
    """Закрывает сессию. Возвращает код карты вышедшего (или None, если токен уже недействителен)."""
    if not token:
        return None
    try:
        profile = me(token)
    except Unauthorized:
        return None
    with db.session() as conn:
        conn.execute("SELECT fn_close_session(%s::char(64))", (token_hash(token),))
    return profile["public"]["code"]


def options() -> dict:
    """Справочники для формы регистрации."""
    return dict(
        categories=[dict(id=k, label=v["label"], comm=v["comm"]) for k, v in DISABILITIES.items()],
        channels=[dict(id=k, label=v) for k, v in COMM_MODES.items()],
        help=[dict(id=k, label=v) for k, v in HELP_OPTIONS.items()],
        groups=[dict(id=k, label=v) for k, v in GROUP_NAMES.items()],
        regions=REGIONS,
    )
