"""Хранилище состояния приложения и бизнес-логика действий.

Рейсы, вызовы SOS и уведомления демо-версия держит в памяти. Цифровые паспорта зарегистрированных
пассажиров лежат в PostgreSQL (см. services/accounts.py и папку db/): сюда они подгружаются при входе
и при сканировании карты сотрудником. Быстрые демо-профили без аккаунта сохраняются в JSON-файл.
"""
import contextvars
import json
import threading
import time
from collections import OrderedDict
from datetime import timedelta

from ..config import now, settings
from ..data.categories import (COMM_MODES, DISABILITIES, FIELD_LABELS, HELP_OPTIONS, ROLE_FIELDS, ROLES)
from ..data.demo import demo_flights, demo_passengers, demo_staff
from ..data.terminals import GATES, NODES, PLACES, STARTS, TERMINALS
from . import accounts
from .errors import AccountError
from .instructions import instructions
from .routing import floor_name, plan_route, plan_to_place, walking_distance


class NotFound(Exception):
    pass


class BadRequest(Exception):
    pass


# Кто сейчас обращается к серверу. Значение ставит ClientSessionMiddleware (main.py) из заголовка X-Client-Id.
current_client = contextvars.ContextVar("ovz_client", default="")
MAX_CLIENTS = 1000


class ClientSession:
    """Личное состояние одного браузера: чьими глазами смотрим, куда идем, кто из сотрудников выбран.
    Рейсы, вызовы SOS и уведомления общие для всех – как в настоящем аэропорте."""
    __slots__ = ("current", "nav_dest", "staff_me", "staff_view")

    def __init__(self):
        self.current, self.nav_dest, self.staff_me, self.staff_view = "OVZ-DEMO01", "gate", 0, None


def _client_field(name):
    return property(lambda self: getattr(self._cs(), name), lambda self, v: setattr(self._cs(), name, v))


class Store:
    def __init__(self):
        self.lock = threading.RLock()
        self.reset_demo()

    current = _client_field("current")
    nav_dest = _client_field("nav_dest")
    staff_me = _client_field("staff_me")
    staff_view = _client_field("staff_view")

    def _cs(self):
        """Состояние текущего браузера. Без заголовка X-Client-Id все работают с одним общим состоянием, как раньше."""
        cid = current_client.get()
        cs = self.sessions.get(cid)
        if cs is None:
            if len(self.sessions) >= MAX_CLIENTS:
                self.sessions.popitem(last=False)             # забываем самого давнего
            cs = self.sessions[cid] = ClientSession()
        else:
            self.sessions.move_to_end(cid)
        return cs

    def reset_demo(self):
        self.flights = demo_flights()
        self.passengers = demo_passengers()
        self.passengers.update(self._load())
        self.staff = demo_staff()
        self.notes = {c: [] for c in self.passengers}
        self.note_seq = 0
        self.sos, self.access_log = [], []
        self.sessions = OrderedDict()

    # ------------------------------------------------------------ хранение профилей
    def _load(self):
        try:
            data = json.loads(settings.profiles_file.read_text(encoding="utf-8"))
            return {c: p for c, p in data.items() if p.get("flight") in (1, 2, 3, 4, 5) and p.get("start") in NODES}
        except (OSError, ValueError):
            return {}

    def save(self):
        own = {c: p for c, p in self.passengers.items() if not p.get("demo") and not p.get("db")}
        try:
            settings.data_dir.mkdir(parents=True, exist_ok=True)
            settings.profiles_file.write_text(json.dumps(own, ensure_ascii=False, indent=2), encoding="utf-8")
        except OSError:
            pass

    # ------------------------------------------------------------ вспомогательное
    @property
    def pas(self):
        return self.passengers[self.current]

    def flight_of(self, p):
        return self.flights[p["flight"]]

    def route_of(self, p, dest=None):
        dest = dest or "gate"
        if dest == "gate":
            return plan_route(p["location"], p["passed"], self.flight_of(p)["gate"], p["dtype"])
        return plan_to_place(p["location"], dest, p["dtype"])

    def notify(self, code, kind, text):
        self.note_seq += 1
        self.notes.setdefault(code, []).insert(0, dict(id=self.note_seq, time=now().strftime("%H:%M"), kind=kind, text=text))

    def flight_view(self, f):
        boarding = f["departure"] - timedelta(minutes=settings.boarding_before_dep)
        term = NODES[f["gate"]]["t"]
        return dict(id=f["id"], number=f["number"], dest=f["dest"], gate=f["gate"], term=term, status=f["status"],
                    airline=f["airline"], departure=f"{f['departure']:%H:%M}", boarding=f"{boarding:%H:%M}",
                    to_boarding=int((boarding - now()).total_seconds() // 60),
                    pax=sum(1 for p in self.passengers.values() if p["flight"] == f["id"]),
                    gates=[g for g, (t, _i) in GATES.items() if t == term], intl=NODES[f["gate"]]["intl"])

    def field_value(self, p, fld):
        if fld == "dtype":
            return DISABILITIES[p["dtype"]]["label"]
        if fld == "help":
            return ", ".join(HELP_OPTIONS[h] for h in p["help"]) or "не требуется"
        if fld == "comm":
            return COMM_MODES[p["comm"]]
        if fld == "companion":
            return "есть" if p["companion"] else "путешествует самостоятельно"
        if fld == "flight":
            f = self.flight_of(p)
            return f"{f['number']} → {f['dest']}, терминал {NODES[f['gate']]['t']}, выход {f['gate']}, вылет {f['departure']:%H:%M}"
        if fld == "location":
            n = NODES[p["location"]]
            return f"{n['name']} ({TERMINALS[n['t']]['name']}, {floor_name(n['f'])})"
        return p.get(fld) or "–"

    # ------------------------------------------------------------ пассажир и навигация
    def select_passenger(self, code):
        if code not in self.passengers:
            raise NotFound(f"Пассажир {code} не найден")
        self.current, self.nav_dest = code, "gate"

    def set_start(self, node):
        if node not in STARTS:
            raise BadRequest("Неизвестная точка начала маршрута")
        p = self.pas
        p["start"] = p["location"] = node
        p["passed"] = []
        self.save()

    def set_destination(self, dest):
        if dest != "gate" and dest not in PLACES:
            raise BadRequest("Неизвестная точка назначения")
        self.nav_dest = dest

    def step(self):
        """Имитация BLE-маяков: пассажир переходит к следующей точке маршрута."""
        p = self.pas
        r = self.route_of(p, self.nav_dest)
        if not r or len(r["path"]) < 2:
            return
        node = r["path"][1]
        p["location"] = node
        nd = NODES[node]
        if nd.get("stage") and nd["t"] == NODES[self.flight_of(p)["gate"]]["t"] and nd["stage"] not in p["passed"]:
            p["passed"].append(nd["stage"])
        self.save()
        new = self.route_of(p, self.nav_dest)
        if new and not new["legs"] and self.nav_dest == "gate":
            self.notify(p["code"], "arrive", f"Вы у выхода на посадку {new['dest']}. Сотрудник выхода получил уведомление о вас.")

    def reset_route(self):
        p = self.pas
        p["location"], p["passed"] = p["start"], []
        self.save()

    # ------------------------------------------------------------ пассажиры из базы данных
    def attach_account(self, prof, welcome=False, switch=True):
        """Подгрузить пассажира из PostgreSQL (prof – словарь из accounts.profile_from_row()["app"]).

        switch=True: приложение начинает работать от его лица (вход или регистрация).
        switch=False: только добавить в память, например чтобы сотрудник мог сканировать карту.
        """
        code = prof["code"]
        old = self.passengers.get(code)
        p = dict(prof, db=True, demo=False)
        p["flight"] = p["flight"] if p["flight"] in self.flights else 1
        if old and old.get("db") and old["start"] == p["start"]:
            p["location"], p["passed"] = old["location"], old["passed"]      # не сбрасываем пройденный путь
        else:
            p["location"], p["passed"] = p["start"], []
        self.passengers[code] = p
        self.notes.setdefault(code, [])
        if welcome:
            fl = self.flights[p["flight"]]
            self.notify(code, "info", f"Профиль создан и сохранен в базе данных. Ваш рейс {fl['number']}, терминал "
                                      f"{NODES[fl['gate']]['t']}, выход {fl['gate']}. Маршрут построен с учетом ваших потребностей.")
        if switch and self.current != code:
            self.current, self.nav_dest = code, "gate"

    def detach_account(self, code):
        """Пассажир вышел из кабинета: приложение возвращается к демо-пассажиру."""
        if self.current == code:
            self.current, self.nav_dest = "OVZ-DEMO01", "gate"

    def ensure_loaded(self, code):
        """Есть ли пассажир с таким кодом карты: в памяти или в базе данных."""
        if code in self.passengers:
            return True
        try:
            prof = accounts.profile_by_card(code)
        except AccountError:                       # база недоступна – сотрудник просто не найдет карту
            return False
        if prof is None:
            return False
        self.attach_account(prof["app"], switch=False)
        return True

    def create_profile(self, d):
        errors = []
        name = str(d.get("name", "")).strip()
        if not name:
            errors.append("укажите имя")
        if d.get("dtype") not in DISABILITIES:
            errors.append("выберите особенности")
        if d.get("comm") not in COMM_MODES:
            errors.append("выберите способ уведомлений")
        if not d.get("consent"):
            errors.append("без согласия на обработку данных профиль создать нельзя (ФЗ-152)")
        if errors:
            raise BadRequest("Проверьте форму: " + "; ".join(errors) + ".")
        flight = d.get("flight") if d.get("flight") in self.flights else 1
        start = d.get("start") if d.get("start") in STARTS else "aex_S"
        n = 1 + sum(1 for p in self.passengers.values() if not p.get("demo"))
        code = f"OVZ-{now():%H%M}{n:02d}"
        self.passengers[code] = dict(code=code, name=name, dtype=d["dtype"],
                                     help=[h for h in d.get("help", []) if h in HELP_OPTIONS], comm=d["comm"],
                                     equipment=str(d.get("equipment", "")).strip(), companion=bool(d.get("companion")),
                                     notes=str(d.get("notes", "")).strip(), flight=flight, start=start,
                                     location=start, passed=[], demo=False)
        self.notes[code] = []
        self.current, self.nav_dest = code, "gate"
        self.save()
        fl = self.flights[flight]
        self.notify(code, "info", f"Профиль создан. Ваш рейс {fl['number']}, терминал {NODES[fl['gate']]['t']}, "
                                  f"выход {fl['gate']}. Маршрут построен с учетом ваших потребностей.")
        return code

    # ------------------------------------------------------------ SOS и сотрудники
    def call_sos(self):
        p = self.pas
        busy = {s["staff"] for s in self.sos if s["status"] != "resolved"}
        free = [s for s in self.staff if s["name"] not in busy] or self.staff
        best = min(free, key=lambda s: walking_distance(s["location"], p["location"]) + (0 if s["role"] == "assist" else 60))
        dist = walking_distance(best["location"], p["location"])
        eta = max(1, round(dist / settings.staff_speed / 60 + (settings.train_ride_sec / 60 if dist > 1500 else 0)))
        self.sos.append(dict(id=len(self.sos) + 1, code=p["code"], name=p["name"], node=p["location"],
                             staff=best["name"], role=best["role"], status="new", eta=eta,
                             time=now().strftime("%H:%M:%S"), created=time.time(), accepted=None))
        self.notify(p["code"], "sos", f"Вызов принят. К вам идет {best['name']} ({ROLES[best['role']]}), "
                                      f"примерно {eta} мин. Оставайтесь на месте.")

    def select_staff(self, index):
        if not 0 <= index < len(self.staff):
            raise NotFound("Сотрудник не найден")
        self.staff_me, self.staff_view = index, None

    def scan_card(self, code):
        code = str(code or "").strip().upper()
        if code and not code.startswith("OVZ-"):
            code = "OVZ-" + code
        self.staff_view = code
        me = self.staff[self.staff_me]
        if code and self.ensure_loaded(code):
            self.access_log.insert(0, dict(time=now().strftime("%H:%M:%S"), who=me["name"], role=ROLES[me["role"]],
                                           pas=self.passengers[code]["name"],
                                           fields=", ".join(FIELD_LABELS[f] for f in ROLE_FIELDS[me["role"]])))

    def _sos_by_id(self, sid):
        s = next((x for x in self.sos if x["id"] == sid), None)
        if s is None:
            raise NotFound("Вызов не найден")
        return s

    def accept_sos(self, sid):
        s, me = self._sos_by_id(sid), self.staff[self.staff_me]
        if s["status"] == "new":
            s["status"], s["accepted"] = "accepted", time.time()
            self.notify(s["code"], "sos", f"{me['name']} принял(а) ваш вызов и уже идет к вам.")

    def resolve_sos(self, sid):
        s = self._sos_by_id(sid)
        if s["status"] == "resolved":
            return
        s["status"] = "resolved"
        s["accepted"] = s["accepted"] or time.time()
        for st in self.staff:
            if st["name"] == s["staff"]:
                st["location"] = s["node"]
        self.notify(s["code"], "sos", "Вызов закрыт: помощь оказана. Хорошего полета!")

    # ------------------------------------------------------------ диспетчер
    def flight_action(self, fid, op, gate=None):
        f = self.flights.get(fid)
        if f is None:
            raise NotFound("Рейс не найден")
        num = f["number"]
        if op == "gate":
            if gate not in GATES or NODES[gate]["t"] != NODES[f["gate"]]["t"]:
                raise BadRequest("Выход должен быть в том же терминале")
            if gate == f["gate"]:
                return
            old, f["gate"] = f["gate"], gate
            msg, kind = f"Внимание! Выход на посадку рейса {num} изменен: {old} → {gate}. Маршрут перестроен автоматически.", "gate"
        elif op == "delay":
            f["departure"] += timedelta(minutes=30)
            f["status"] = "Задержан"
            msg, kind = f"Рейс {num} задержан на 30 минут. Новое время вылета – {f['departure']:%H:%M}.", "delay"
        elif op == "boarding":
            f["status"] = "Посадка"
            msg, kind = f"Началась посадка на рейс {num}, выход {f['gate']}. Пассажиров с ОВЗ приглашают первыми.", "boarding"
        elif op == "cancel":
            f["status"] = "Отменен"
            msg, kind = f"Рейс {num} отменен. Сотрудник службы сопровождения поможет с переоформлением.", "cancel"
        else:
            raise BadRequest("Неизвестное действие с рейсом")
        for p in self.passengers.values():
            if p["flight"] == f["id"]:
                self.notify(p["code"], kind, msg)

    # ------------------------------------------------------------ состояние для интерфейса
    def state(self):
        p = self.pas
        f = self.flight_view(self.flight_of(p))
        route = self.route_of(p, self.nav_dest)
        steps = [dict(kind=k, node=n, text=t) for k, n, t in instructions(route, p["dtype"])] if route else []
        me = self.staff[self.staff_me]
        card = None
        if self.staff_view:
            q = self.passengers.get(self.staff_view)
            if q is None:
                card = dict(error=f"Карта {self.staff_view} не найдена.")
            else:
                fields = ROLE_FIELDS[me["role"]]
                card = dict(code=q["code"], name=q["name"], dtype=DISABILITIES[q["dtype"]]["label"],
                            rows=[[FIELD_LABELS[x], self.field_value(q, x)] for x in fields],
                            hidden=[FIELD_LABELS[x] for x in FIELD_LABELS if x not in fields],
                            tips=DISABILITIES[q["dtype"]]["tips"])
        calls = []
        for s in self.sos:
            if s["status"] == "resolved":
                continue
            q = self.passengers[s["code"]]
            calls.append(dict(id=s["id"], name=s["name"], status=s["status"], time=s["time"], staff=s["staff"],
                              role=ROLES[s["role"]], eta=s["eta"], code=s["code"], dtype=DISABILITIES[q["dtype"]]["label"],
                              place=NODES[s["node"]]["name"], term=TERMINALS[NODES[s["node"]]["t"]]["name"],
                              meters=round(walking_distance(me["location"], s["node"])),
                              tips=DISABILITIES[q["dtype"]]["tips"][:2]))
        reactions = [s["accepted"] - s["created"] for s in self.sos if s["accepted"]]
        counts = {}
        for q in self.passengers.values():
            t = NODES[q["location"]]["t"]
            counts[t] = counts.get(t, 0) + 1
        return dict(
            current=self.current,
            passengers=[dict(code=q["code"], name=q["name"], dtype=q["dtype"], label=DISABILITIES[q["dtype"]]["label"],
                             flight=self.flight_of(q)["number"], gate=self.flight_of(q)["gate"],
                             term=NODES[self.flight_of(q)["gate"]]["t"]) for q in self.passengers.values()
                        if not q.get("db") or q["code"] == self.current],
            p=dict(code=p["code"], name=p["name"], first=p["name"].split()[0], dtype=p["dtype"],
                   label=DISABILITIES[p["dtype"]]["label"], comm=p["comm"], comm_label=COMM_MODES[p["comm"]],
                   help=[HELP_OPTIONS[h] for h in p["help"]], equipment=p["equipment"] or "–", notes=p["notes"],
                   start=p["start"], start_name=NODES[p["start"]]["name"], location=p["location"]),
            flight=f,
            flights=[self.flight_view(x) for x in self.flights.values()],
            nav=dict(dest=self.nav_dest,
                     route=route and dict(path=route["path"], meters=route["meters"], minutes=route["minutes"],
                                          terms=route["terms"], train=route["train"], dest=route["dest"]),
                     steps=steps),
            notes=self.notes.get(self.current, [])[:30],
            note_seq=self.note_seq,
            my_sos=next((dict(status=s["status"], staff=s["staff"], role=ROLES[s["role"]], eta=s["eta"],
                              place=NODES[s["node"]]["name"]) for s in reversed(self.sos)
                         if s["code"] == self.current and s["status"] != "resolved"), None),
            staff=[dict(name=s["name"], role=ROLES[s["role"]], term=TERMINALS[NODES[s["location"]]["t"]]["name"])
                   for s in self.staff],
            staff_me=self.staff_me, card=card, calls=calls,
            stats=dict(passports=len(self.passengers), notes=sum(len(v) for v in self.notes.values()),
                       sos=len(self.sos), reaction=f"{round(sum(reactions) / len(reactions))} с" if reactions else "–"),
            counts=counts, log=self.access_log[:12])


store = Store()
