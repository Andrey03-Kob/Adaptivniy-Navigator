"""Терминалы Шереметьево: точки и участки цифровой карты.

Схемы упрощенные: реальное расположение терминалов, этажей и переходов, но без точных обмеров.
Номера выходов на посадку условные. Статус терминалов – по открытым данным на 2024 год.
"""
import math


TERMINALS = {
    "B": dict(short="внутренние рейсы", name="Терминал B", complex="Северный комплекс", open=True,
              status="Работает · внутренние рейсы «Аэрофлота» и «России»", scale=0.45,
              floors={2: "2 этаж – вылет: регистрация, досмотр, выходы на посадку",
                      1: "1 этаж – вход, прилет, северная станция Аэроэкспресса",
                      0: "−1 этаж – межтерминальный поезд"}),
    "C": dict(short="международные рейсы", name="Терминал C", complex="Северный комплекс", open=True,
              status="Работает · международные рейсы", scale=0.42,
              floors={3: "3 этаж – зона вылета, выходы на посадку",
                      2: "2 этаж – регистрация, паспортный контроль, досмотр",
                      1: "1 этаж – вход, прилет, галерея в терминал B"}),
    "D": dict(short="рейсы «Победы»", name="Терминал D", complex="Южный комплекс", open=True,
              status="Работает · рейсы «Победы» (с июня 2024 г.)", scale=0.55,
              floors={3: "3 этаж – зона вылета, выходы на посадку",
                      2: "2 этаж – регистрация (внутренние и международные), контроль",
                      1: "1 этаж – вход, прилет, переход к Аэроэкспрессу и поезду"}),
    "S": dict(short="Аэроэкспресс и поезд", name="Транспортный узел", complex="Южный комплекс", open=True,
              status="Южная станция Аэроэкспресса и межтерминального поезда, между D и E", scale=0.35,
              floors={1: "Уровень платформ – Аэроэкспресс, переходы в терминалы D и E",
                      0: "−1 этаж – межтерминальный поезд"}),
    "E": dict(short="не работает", name="Терминал E", complex="Южный комплекс", open=False,
              status="Не работает с 2020 г. (по данным на 2024 г.)", scale=0.40,
              floors={3: "3 этаж – выходы на посадку", 2: "2 этаж – регистрация, паспортный контроль",
                      1: "1 этаж – вход, прилет, переходы в D и F"}),
    "F": dict(short="не работает", name="Терминал F", complex="Южный комплекс", open=False,
              status="Законсервирован (по данным на 2024 г.)", scale=0.40,
              floors={3: "3 этаж – посадка на рейс", 2: "2 этаж – регистрация, паспортный контроль",
                      1: "1 этаж – вход, прилет, галерея из терминала E"}),
}
TERM_ORDER = ["B", "C", "D", "S", "E", "F"]
TERM_IN = {"B": "в терминал B", "C": "в терминал C", "D": "в терминал D", "E": "в терминал E",
           "F": "в терминал F", "S": "в транспортный узел (Аэроэкспресс и поезд)"}

# Расположение блоков на обзорной схеме аэропорта (условные единицы 1100 × 400)
OVERVIEW = {"B": (110, 60, 470, 165), "C": (500, 60, 780, 165),
            "D": (40, 250, 320, 355), "S": (350, 262, 500, 343), "E": (530, 250, 760, 355),
            "F": (790, 250, 1060, 355)}

GATES = {  # выход: (терминал, международный ли рейс)
    "B03": ("B", False), "B07": ("B", False), "B14": ("B", False), "B18": ("B", False),
    "C31": ("C", True), "C35": ("C", True), "C42": ("C", True), "C47": ("C", True),
    "D04": ("D", False), "D09": ("D", False), "D16": ("D", True), "D22": ("D", True),
    "E31": ("E", True), "E33": ("E", True), "E40": ("E", True), "E44": ("E", True),
    "F51": ("F", True), "F54": ("F", True), "F60": ("F", True), "F63": ("F", True),
}

EDGE_STYLE = {"walk": ("#B8C0CC", None), "gallery": ("#7C8DB5", None), "narrow": ("#9E7B5F", (3, 4)),
              "ramp": ("#079455", None), "travelator": ("#0BA5EC", (12, 4)), "stairs": ("#D92D20", (8, 5)),
              "escalator": ("#F79009", (10, 4)), "elevator": ("#7A2E9E", (2, 4)), "train": ("#0B1F4B", (14, 6))}
EDGE_NAMES = {"walk": "проход", "gallery": "галерея", "narrow": "узкий проход", "ramp": "пандус",
              "travelator": "траволатор", "stairs": "лестница", "escalator": "эскалатор", "elevator": "лифт",
              "train": "поезд"}
NODE_COLORS = {"entry": "#0B1F4B", "service": "#079455", "wc": "#0E9384", "hall": "#98A2B3",
               "stage": "#F79009", "vertical": "#7A2E9E", "gate": "#FFD200", "rail": "#D92D20",
               "train": "#1A56DB", "link": "#7C8DB5"}
VERTICAL_LEN = {"escalator": 20, "stairs": 20, "elevator": 8}
VERTICAL_TIME = {"escalator": 15, "stairs": 30, "elevator": 60}


def build_airport():
    """Строит граф: узлы (точки терминалов) и ребра (проходы между ними)."""
    N, E = {}, []

    def node(i, t, f, x, y, kind, short, name, landmark, **kw):
        N[i] = dict(t=t, f=f, x=x, y=y, kind=kind, short=short, name=name, landmark=landmark, **kw)

    def edge(a, b, typ, length=None):
        E.append([a, b, typ, length])

    def terminal(T, floors, passport, gates):
        p = T + "_"
        tl = f"терминал {T}"
        # ---- 1 этаж: вход, помощь, зал, вертикальный узел
        node(p + "ent", T, 1, 70, 140, "entry", "Вход", f"Вход в {tl} (досмотр на входе)",
             "автоматические двери, рамка досмотра; крайняя рамка – широкая")
        node(p + "help", T, 1, 210, 140, "service", "Помощь МГН", f"Стойка помощи МГН – {tl}",
             "синяя стойка со знаком доступности, кнопка вызова")
        node(p + "wc1", T, 1, 210, 250, "wc", "WC МГН", f"Туалет для МГН – {tl}, 1 эт.",
             "широкая дверь с кнопкой")
        node(p + "hall1", T, 1, 350, 140, "hall", "Зал 1 эт.", f"Центральный зал 1 этажа ({tl})",
             "колонна с большим табло вылета")
        node(p + "esc1", T, 1, 480, 75, "vertical", "Эскалатор", "Эскалаторы на 2 этаж", "звуковой маячок у эскалатора")
        node(p + "st1", T, 1, 480, 215, "vertical", "Лестница", "Лестница на 2 этаж", "контрастная разметка ступеней")
        node(p + "lift1", T, 1, 600, 140, "vertical", "Лифт", "Лифт (1 этаж)", "стеклянная шахта, кнопки со шрифтом Брайля")
        for a, b in (("ent", "help"), ("help", "wc1"), ("help", "hall1"), ("hall1", "esc1"), ("hall1", "st1"),
                     ("hall1", "lift1"), ("esc1", "lift1"), ("st1", "lift1")):
            edge(p + a, p + b, "walk")
        # ---- 2 этаж: регистрация, (паспортный контроль), досмотр
        node(p + "esc2", T, 2, 480, 75, "vertical", "Эскалатор", "Площадка у эскалаторов (2 эт.)", "звуковой маячок")
        node(p + "st2", T, 2, 480, 215, "vertical", "Лестница", "Лестница (2 эт.)", "поручни с тактильными метками")
        node(p + "lift2", T, 2, 600, 140, "vertical", "Лифт", "Лифт (2 этаж)", "стеклянная шахта")
        node(p + "hall2", T, 2, 720, 140, "hall", "Зал регистрации", f"Зал регистрации ({tl})", "табло регистрации над стойками")
        node(p + "chk", T, 2, 830, 50, "stage", "Регистрация", "Стойки регистрации", "ряд стоек, желтые номера", stage="checkin")
        node(p + "chkm", T, 2, 830, 235, "stage", "Регистрация МГН", "Стойка регистрации для МГН", "низкая стойка со знаком доступности",
             stage="checkin", mgn=True)
        node(p + "sec", T, 2, 1050, 70, "stage", "Досмотр", "Предполетный досмотр", "рамки металлоискателей", stage="security")
        node(p + "secm", T, 2, 1050, 235, "stage", "Досмотр МГН", "Досмотр – широкая линия для МГН", "линия со знаком доступности",
             stage="security", mgn=True)
        edge(p + "esc1", p + "esc2", "escalator")
        edge(p + "st1", p + "st2", "stairs")
        edge(p + "lift1", p + "lift2", "elevator")
        for a, b in (("esc2", "hall2"), ("lift2", "hall2"), ("st2", "lift2"), ("esc2", "lift2"),
                     ("hall2", "chk"), ("hall2", "chkm"), ("chk", "chkm")):
            edge(p + a, p + b, "walk")
        if passport:
            node(p + "pas", T, 2, 945, 150, "stage", "Паспортный контроль", "Паспортный контроль",
                 "кабины пограничников, крайняя – с пониженным окном", stage="passport")
            edge(p + "chk", p + "pas", "walk")
            edge(p + "chkm", p + "pas", "walk")
            edge(p + "pas", p + "sec", "narrow")
            edge(p + "pas", p + "secm", "walk")
        if not passport or any(not intl for _, intl in gates):
            edge(p + "chk", p + "sec", "narrow")
            edge(p + "chkm", p + "secm", "walk")
        g = [name for name, _ in gates]
        if floors == 2:
            # зона вылета на том же 2 этаже
            node(p + "air", T, 2, 1160, 150, "hall", "Зона вылета", "Зона вылета", "магазины и табло вылета")
            for a in ("sec", "secm"):
                edge(p + a, p + "air", "walk")
            gpos = [(1160, 40), (1160, 255)]
            far = (1300, 150)
            pst, ptr = (1230, 90), (1230, 210)
            airnode = p + "air"
            top = 2
        else:
            node(p + "aesc2", T, 2, 1160, 70, "vertical", "Эскалатор", "Эскалаторы в зону вылета", "звуковой маячок")
            node(p + "alift2", T, 2, 1250, 150, "vertical", "Лифт", "Лифт в зону вылета", "кнопки со шрифтом Брайля")
            node(p + "aesc3", T, 3, 1160, 70, "vertical", "Эскалатор", "Эскалаторы (3 эт.)", "звуковой маячок")
            node(p + "alift3", T, 3, 1250, 150, "vertical", "Лифт", "Лифт (3 этаж)", "стеклянная шахта")
            node(p + "air", T, 3, 1000, 150, "hall", "Зона вылета", "Зона вылета (3 эт.)", "табло вылета и кафе")
            node(p + "wc3", T, 3, 1110, 255, "wc", "WC МГН", "Туалет для МГН (зона вылета)", "широкая дверь с кнопкой")
            for a, b in (("sec", "aesc2"), ("secm", "alift2"), ("sec", "alift2"), ("secm", "aesc2"), ("aesc2", "alift2")):
                edge(p + a, p + b, "walk")
            edge(p + "aesc2", p + "aesc3", "escalator")
            edge(p + "alift2", p + "alift3", "elevator")
            for a, b in (("aesc3", "air"), ("alift3", "air"), ("air", "wc3")):
                edge(p + a, p + b, "walk")
            gpos = [(1000, 40), (1000, 260)]
            far = (690, 150)
            pst, ptr = (850, 90), (850, 210)
            airnode = p + "air"
            top = 3
        node(p + "pst", T, top, *pst, "hall", "Лестн. переход", "Лестничный переход к дальним выходам", "перила с тактильными метками")
        node(p + "ptr", T, top, *ptr, "hall", "Траволатор", "Траволатор к дальним выходам", "движущаяся дорожка с поручнями")
        node(p + "far", T, top, *far, "hall", "Дальние выходы", "Галерея дальних выходов", "указатели выходов")
        edge(airnode, p + "pst", "stairs")
        edge(p + "pst", p + "far", "stairs")
        edge(airnode, p + "ptr", "travelator")
        edge(p + "ptr", p + "far", "travelator")
        for k, (name, intl) in enumerate(gates):
            x, y = gpos[k] if k < 2 else (far[0], 40 if k == 2 else 260)
            node(name, T, top, x, y, "gate", name, f"Выход на посадку {name}", "желтое табло с номером выхода",
                 gate=True, intl=intl)
            edge(airnode if k < 2 else p + "far", name, "walk")

    terminal("B", 2, False, [(g, i) for g, (t, i) in GATES.items() if t == "B"])
    terminal("C", 3, True, [(g, i) for g, (t, i) in GATES.items() if t == "C"])
    terminal("D", 3, True, [(g, i) for g, (t, i) in GATES.items() if t == "D"])
    terminal("E", 3, True, [(g, i) for g, (t, i) in GATES.items() if t == "E"])
    terminal("F", 3, True, [(g, i) for g, (t, i) in GATES.items() if t == "F"])

    # ---- Северный комплекс: Аэроэкспресс, спуск к поезду, галерея B ↔ C
    node("aex_N", "B", 1, 350, 255, "rail", "Аэроэкспресс", "Аэроэкспресс – северная станция (терминал B)",
         "платформа на 1 этаже, выход к залу прилета")
    node("B_apmd", "B", 1, 720, 240, "vertical", "К поезду", "Спуск к межтерминальному поезду", "указатель «Поезд к D, E, F»")
    node("B_galC", "B", 1, 1000, 140, "link", "→ C", "Галерея в терминал C", "крытая галерея, указатели «C»")
    node("B_lift0", "B", 0, 600, 140, "vertical", "Лифт", "Лифт (−1 этаж)", "кнопки со шрифтом Брайля")
    node("B_apme0", "B", 0, 720, 140, "vertical", "Эскалатор", "Эскалаторы к платформе", "звуковой маячок")
    node("apm_N", "B", 0, 860, 140, "train", "Поезд", "Межтерминальный поезд – северная станция",
         "платформа с раздвижными дверями, вход без ступенек")
    edge("B_hall1", "aex_N", "walk")
    edge("B_hall1", "B_apmd", "walk")
    edge("B_lift1", "B_apmd", "walk")
    edge("B_hall1", "B_galC", "walk")
    edge("B_lift1", "B_galC", "walk")
    edge("B_apmd", "B_apme0", "escalator")
    edge("B_lift1", "B_lift0", "elevator")
    edge("B_lift0", "apm_N", "walk")
    edge("B_apme0", "apm_N", "walk")
    edge("B_lift0", "B_apme0", "walk")
    node("C_galB", "C", 1, 70, 255, "link", "← B", "Галерея из терминала B", "крытая галерея")
    edge("C_galB", "C_help", "walk")
    edge("B_galC", "C_galB", "gallery", 220)

    # ---- Южный транспортный узел: Аэроэкспресс и поезд между D и E
    node("aex_S", "S", 1, 260, 140, "rail", "Аэроэкспресс", "Аэроэкспресс – южная станция",
         "платформа, выход в переходную зону")
    node("S_hub", "S", 1, 620, 140, "hall", "Переход D ↔ E", "Переходная зона между терминалами D и E",
         "развилка: налево – D, направо – E")
    node("S_lift1", "S", 1, 820, 75, "vertical", "Лифт", "Лифт к поезду", "кнопки со шрифтом Брайля")
    node("S_esc1", "S", 1, 820, 215, "vertical", "Эскалатор", "Эскалатор к поезду", "звуковой маячок")
    node("S_lift0", "S", 0, 820, 75, "vertical", "Лифт", "Лифт (−1 этаж)", "стеклянная шахта")
    node("S_esc0", "S", 0, 820, 215, "vertical", "Эскалатор", "Эскалатор (−1 этаж)", "звуковой маячок")
    node("apm_S", "S", 0, 1080, 140, "train", "Поезд", "Межтерминальный поезд – южная станция",
         "платформа с раздвижными дверями, вход без ступенек")
    for a, b in (("aex_S", "S_hub"), ("S_hub", "S_lift1"), ("S_hub", "S_esc1"), ("S_lift0", "apm_S"),
                 ("S_esc0", "apm_S"), ("S_lift0", "S_esc0")):
        edge(a, b, "walk")
    edge("S_lift1", "S_lift0", "elevator")
    edge("S_esc1", "S_esc0", "escalator")
    node("D_galS", "D", 1, 1000, 140, "link", "→ Аэроэкспресс", "Переход к Аэроэкспрессу и поезду", "указатели «Аэроэкспресс»")
    node("E_galS", "E", 1, 70, 255, "link", "← D", "Переход из транспортного узла", "крытый переход")
    node("E_galF", "E", 1, 1000, 140, "link", "→ F", "Галерея в терминал F", "крытая галерея")
    node("F_galE", "F", 1, 70, 255, "link", "← E", "Галерея из терминала E", "крытая галерея")
    edge("D_hall1", "D_galS", "walk")
    edge("D_lift1", "D_galS", "walk")
    edge("E_lift1", "E_galF", "walk")
    edge("E_galS", "E_help", "walk")
    edge("E_hall1", "E_galF", "walk")
    edge("F_galE", "F_help", "walk")
    edge("D_galS", "S_hub", "gallery", 160)
    edge("S_hub", "E_galS", "gallery", 130)
    edge("E_galF", "F_galE", "gallery", 210)
    edge("apm_N", "apm_S", "train", 2000)

    # длины ребер в метрах
    for e in E:
        a, b, typ, length = e
        if length is None:
            na, nb = N[a], N[b]
            if na["f"] != nb["f"]:
                e[3] = VERTICAL_LEN[typ]
            else:
                e[3] = round(math.dist((na["x"], na["y"]), (nb["x"], nb["y"])) * TERMINALS[na["t"]]["scale"])
    return N, E


NODES, EDGES = build_airport()


STARTS = ["aex_S", "aex_N", "B_ent", "C_ent", "D_ent", "E_ent", "F_ent"]
PLACES = {  # «Куда» кроме своего выхода: тип точки → узлы
    "help": ("Ближайшая стойка помощи МГН", [k for k in NODES if k.endswith("_help") and TERMINALS[NODES[k]["t"]]["open"]]),
    "wc": ("Ближайший туалет для МГН", [k for k, v in NODES.items() if v["kind"] == "wc" and TERMINALS[v["t"]]["open"]]),
    "aex": ("Аэроэкспресс", ["aex_N", "aex_S"]),
}
