"""Объекты поэтажных планов: здание, зоны, стойки, рамки, багаж, кафе, платформы."""
from .terminals import GATES, NODES, TERMINALS


ZONE_STYLE = {  # заливка, обводка, цвет подписи
    "outside": ("#DDE2EA", "#C3CCDA", "#475467"), "building": ("#FFFFFF", "#AAB4C3", "#475467"),
    "land": ("#F8FAFC", "#D5DCE8", "#475467"), "air": ("#EDF3FF", "#BFD2FB", "#1A4FB8"),
    "control": ("#FFF5E1", "#F2CF8A", "#8A5A00"), "shop": ("#F3EEFF", "#D6C8F5", "#5B3FA0"),
    "food": ("#FFEFE8", "#F6C6B3", "#A3401A"), "service": ("#E8F7F0", "#A7DCC4", "#05603A"),
    "platform": ("#ECEFF3", "#B8C2D0", "#344054"), "lounge": ("#FFF9E3", "#EFD98B", "#7A5A00"),
    "corridor": ("#E8EEF7", "#B8C7DE", "#1A4FB8"), "core": ("#F2EEF8", "#D8CCEA", "#5B3FA0"),
    "bag": ("#F2F4F7", "#C9D0DB", "#475467"), "tech": ("#EEF0F3", "#D5DCE8", "#98A2B3"),
}
ICON_STYLE = {"help": ("#1A56DB", "♿"), "wc": ("#0E9384", "WC"), "lift": ("#7A2E9E", "⇅"),
              "esc": ("#F79009", "⇗"), "stairs": ("#D92D20", "≡"), "rail": ("#D92D20", "А"),
              "train": ("#0B1F4B", "Ⓜ"), "entry": ("#0B1F4B", "⇨"), "P": ("#1A56DB", "P"), "taxi": ("#E0A800", "T"),
              "info": ("#1A56DB", "i"), "cafe": ("#A3401A", "☕"), "bag": ("#475467", "▣")}


def node_icon(k):
    """Пиктограмма для точки маршрута (или None – тогда рисуется кружок)."""
    n = NODES[k]
    if n["kind"] == "service":
        return "help"
    if n["kind"] == "wc":
        return "wc"
    if n["kind"] == "rail":
        return "rail"
    if n["kind"] == "train":
        return "train"
    if n["kind"] == "entry":
        return "entry"
    if n["kind"] == "vertical":
        return "lift" if "Лифт" in n["name"] else ("esc" if "скалатор" in n["name"] or "Спуск" in n["name"] else "stairs")
    return None


def build_decor():
    DEC = {t: {} for t in TERMINALS}

    def add(t, f, **item):
        DEC[t].setdefault(f, []).append(item)

    def zone(t, f, x, y, w, h, s, label=None):
        add(t, f, t_="zone", x=x, y=y, w=w, h=h, s=s, label=label)

    def desks(t, f, x, y, n, w=12, h=14, gap=6, d="h", color="#98A2B3"):
        add(t, f, t_="desks", x=x, y=y, n=n, w=w, h=h, gap=gap, d=d, color=color)

    def seats(t, f, x, y, cols, rows):
        add(t, f, t_="seats", x=x, y=y, cols=cols, rows=rows)

    def icon(t, f, x, y, kind):
        add(t, f, t_="icon", x=x, y=y, kind=kind)

    def text(t, f, x, y, s, anchor="start", bold=False):
        add(t, f, t_="text", x=x, y=y, text=s, anchor=anchor, bold=bold)

    def belt(t, f, x, y, w, h):
        add(t, f, t_="belt", x=x, y=y, w=w, h=h)

    def track(t, f, x1, x2, y, train=None, tx=None, tw=300, color="#0B1F4B"):
        add(t, f, t_="track", x1=x1, x2=x2, y=y)
        if train is not None:
            add(t, f, t_="train", x=tx, y=y - 18, w=tw, h=30, label=train, color=color)

    def lounge(t, f, gx, gy):
        y = max(-4, min(gy - 26, 226))
        zone(t, f, gx - 58, y, 116, 52, "lounge")
        seats(t, f, gx - 50, y + 8 if gy < 140 else y + 30, 9, 1)
        seats(t, f, gx + 8, y + 8 if gy < 140 else y + 30, 4, 1)

    links_right = {"B": "Галерея в терминал C  →", "D": "К Аэроэкспрессу и поезду  →", "E": "Галерея в терминал F  →"}
    links_left = {"C": "← из терминала B", "E": "← из транспортного узла", "F": "← из терминала E"}

    for T in ("B", "C", "D", "E", "F"):
        floors = TERMINALS[T]["floors"]
        top = 2 if T == "B" else 3
        gates = [g for g, (t, _i) in GATES.items() if t == T]
        # ---------- 1 этаж
        zone(T, 1, -16, -8, 52, 286, "outside")
        icon(T, 1, 10, 40, "taxi")
        icon(T, 1, 10, 230, "P")
        zone(T, 1, 40, -8, 1280, 286, "building")
        zone(T, 1, 130, 8, 300, 262, "land", "Зал прилета и встречающих")
        zone(T, 1, 160, 108, 100, 66, "service")
        zone(T, 1, 445, 30, 190, 214, "core")
        zone(T, 1, 745, 8, 230, 105, "bag", "Выдача багажа")
        belt(T, 1, 770, 40, 80, 52)
        belt(T, 1, 870, 40, 80, 52)
        zone(T, 1, 745, 175, 110, 95, "food", "Кафе")
        seats(T, 1, 760, 205, 7, 4)
        zone(T, 1, 865, 175, 110, 95, "shop", "Аптека")
        if T in links_right:
            zone(T, 1, 985, 118, 335, 44, "corridor", links_right[T])
            zone(T, 1, 1000, 8, 310, 100, "shop", "Кассы авиакомпаний")
            desks(T, 1, 1030, 60, 8, w=20, h=12, gap=12)
            zone(T, 1, 1000, 172, 310, 98, "service", "Камера хранения · зал ожидания")
            seats(T, 1, 1030, 210, 18, 4)
        else:
            zone(T, 1, 1000, 8, 310, 262, "land", "Зал ожидания")
            seats(T, 1, 1030, 60, 20, 8)
        if T in links_left:
            zone(T, 1, -16, 236, 130, 40, "corridor", links_left[T])
        if T == "B":
            zone(T, 1, 270, 216, 170, 62, "platform", "Платформа")
            track(T, 1, 262, 445, 272)
            zone(T, 1, 660, 205, 120, 66, "core")
        # ---------- 2 этаж
        zone(T, 2, 40, -8, 1280, 286, "building")
        zone(T, 2, 60, 8, 370, 112, "food", "Фуд-корт")
        seats(T, 2, 85, 45, 26, 5)
        zone(T, 2, 60, 168, 370, 102, "shop", "Магазины · кассы · банкоматы")
        for i in range(5):
            zone(T, 2, 80 + i * 68, 200, 58, 56, "shop")
        zone(T, 2, 445, 30, 190, 214, "core")
        zone(T, 2, 660, 8, 220, 262, "land", "Зал регистрации")
        desks(T, 2, 760, 26, 6, w=12, h=12, gap=6)
        add(T, 2, t_="line", x1=752, y1=22, x2=870, y2=22)
        desks(T, 2, 800, 268, 1, w=44, h=8, color="#1A56DB")
        if "passport" in floors.get(2, "").lower() or T in ("C", "D", "E", "F"):
            zone(T, 2, 900, 88, 92, 124, "control", "Паспорт")
            desks(T, 2, 912, 108, 4, w=14, h=14, gap=10, d="v")
        zone(T, 2, 1000, 8, 105, 262, "control", "Досмотр")
        desks(T, 2, 1022, 28, 4, w=8, h=26, gap=12, color="#8A5A00")
        desks(T, 2, 1022, 256, 1, w=56, h=10, color="#1A56DB")
        if top == 2:
            zone(T, 2, 1110, -8, 210, 286, "air", "Зона вылета")
            for g in gates:
                lounge(T, 2, NODES[g]["x"], NODES[g]["y"])
        else:
            zone(T, 2, 1110, -8, 210, 286, "air", "Чистая зона")
            text(T, 2, 1215, 250, "↑ в зону вылета", "middle", True)
        # ---------- 3 этаж (зона вылета)
        if top == 3:
            zone(T, 3, 40, -8, 1280, 286, "building")
            zone(T, 3, 60, 8, 230, 120, "lounge", "Бизнес-зал")
            seats(T, 3, 80, 50, 15, 5)
            zone(T, 3, 60, 150, 230, 120, "service", "Детская комната")
            zone(T, 3, 310, 8, 230, 262, "shop", "Duty Free")
            for i in range(4):
                desks(T, 3, 335, 50 + i * 52, 9, w=16, h=8, gap=6, color="#B4A2E0")
            zone(T, 3, 560, -8, 760, 286, "air", "Зона вылета")
            zone(T, 3, 732, 116, 96, 68, "food", "Кафе")
            seats(T, 3, 742, 140, 6, 3)
            zone(T, 3, 1125, 30, 185, 160, "core")
            zone(T, 3, 1070, 228, 80, 46, "service")
            for g in gates:
                lounge(T, 3, NODES[g]["x"], NODES[g]["y"])
    # ---------- терминал B, −1 этаж: межтерминальный поезд
    zone("B", 0, 40, -8, 500, 286, "tech", "Технические помещения")
    zone("B", 0, 560, 30, 760, 175, "platform", "Платформа межтерминального поезда")
    track("B", 0, 560, 1320, 238, "Поезд → D, E, F", 760, 320)
    text("B", 0, 1300, 270, "тоннель ~2 км · ~4 мин →", "end", True)
    # ---------- транспортный узел (между D и E)
    zone("S", 1, 40, -8, 1280, 286, "building")
    zone("S", 1, 60, 8, 400, 200, "platform", "Аэроэкспресс – платформа")
    track("S", 1, 50, 470, 250, "", 90, 320, "#D92D20")
    zone("S", 1, 480, 8, 400, 200, "land", "Переходная зона")
    zone("S", 1, 780, 30, 90, 214, "core")
    zone("S", 1, 480, 226, 150, 50, "corridor", "← в терминал D")
    zone("S", 1, 650, 226, 120, 50, "corridor", "в терминал E →")
    zone("S", 1, 895, 8, 415, 262, "service", "Зал ожидания · кассы Аэроэкспресса")
    seats("S", 1, 930, 70, 20, 6)
    desks("S", 1, 930, 220, 8, w=22, h=12, gap=14)
    zone("S", 0, 40, -8, 700, 286, "tech", "Технические помещения")
    zone("S", 0, 760, 30, 560, 175, "platform", "Платформа межтерминального поезда")
    track("S", 0, 760, 1320, 262, "Поезд → B, C", 900, 290)
    text("S", 0, 1310, 222, "← тоннель ~2 км к северному комплексу (B, C)", "end", True)
    return DEC


DECOR = build_decor()
