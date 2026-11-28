"""Пошаговые подсказки по маршруту: формулировки зависят от типа ОВЗ."""
import math

from ..data.terminals import NODES, TERM_IN, VERTICAL_TIME
from .routing import floor_name


TRAIN_TO = {"apm_N": "северной станции (терминалы B и C)", "apm_S": "южной станции (терминалы D, E, F)"}

STOP_TEXT = {
    "checkin": "Регистрация: покажите цифровую карту – сотрудник сразу увидит ваши потребности.",
    "passport": "Паспортный контроль: приготовьте паспорт и покажите цифровую карту пограничнику.",
    "security": "Досмотр: покажите цифровую карту – сотрудник уже знает, как вам помочь.",
    "gate": "Вы у выхода на посадку {gate}. Сотрудник выхода знает о вас, пассажиров с ОВЗ приглашают первыми.",
    "place": "Вы на месте: {place}.",
}


def _turn(v1, v2):
    ang = math.degrees(math.atan2(v1[0] * v2[1] - v1[1] * v2[0], v1[0] * v2[0] + v1[1] * v2[1]))
    if abs(ang) < 35:
        return "straight"
    if abs(ang) > 150:
        return "back"
    return "right" if ang > 0 else "left"


def instructions(route, dtype):
    steps, prev = [], None
    simple = dtype == "cognitive"
    legs = route["legs"]
    merged, merged_len = None, 0
    for i, (a, b, t, l) in enumerate(legs):
        na, nb = NODES[a], NODES[b]
        if t in VERTICAL_TIME and i + 1 < len(legs):
            a2, b2, t2, _ = legs[i + 1]
            if t2 == t and (NODES[b2]["f"] - NODES[a2]["f"]) * (nb["f"] - na["f"]) > 0:
                continue  # лифт/эскалатор едет дальше – объединяем в одну подсказку
        if t in ("travelator", "stairs") and na["f"] == nb["f"] and i + 1 < len(legs) and legs[i + 1][2] == t \
                and b not in route["stops"]:
            merged = (merged or a, (merged_len or 0) + l)
            merged, merged_len = merged
            continue
        if merged:
            a, l = merged, l + merged_len
            na = NODES[a]
            merged, merged_len = None, 0
        if t == "train":
            text = (f"Сядьте в межтерминальный поезд до {TRAIN_TO[b]}. Поезд бесплатный, "
                    f"ходит каждые несколько минут, вход в вагон без ступенек, в пути около 4 минут.")
            prev = None
        elif t == "gallery":
            text = f"Перейдите по крытой галерее {TERM_IN[nb['t']]} (≈{l} м)."
            prev = None
        elif na["f"] != nb["f"]:
            verb = "Поднимитесь" if nb["f"] > na["f"] else "Спуститесь"
            how = {"elevator": "на лифте", "escalator": "на эскалаторе", "stairs": "по лестнице"}[t]
            text = f"{verb} {how} на {floor_name(nb['f'])}."
            if t == "elevator" and dtype == "blind":
                text += " Кнопки продублированы шрифтом Брайля, лифт объявляет этаж."
            prev = None
        else:
            vec = (nb["x"] - na["x"], nb["y"] - na["y"])
            turn = _turn(prev, vec) if prev else None
            if simple:
                start = {None: "Идите", "straight": "Идите прямо", "left": "Поверните налево. Идите",
                         "right": "Поверните направо. Идите", "back": "Развернитесь. Идите"}[turn]
                text = f"{start} до места «{nb['short']}»."
            else:
                how = {"walk": "пройдите", "narrow": "пройдите через узкий проход", "ramp": "пройдите по пандусу",
                       "stairs": "пройдите по лестничному переходу",
                       "travelator": "проедьте по траволатору (движущейся дорожке)"}[t]
                pre = {None: "", "straight": "Продолжайте прямо: ", "left": "Поверните налево и ",
                       "right": "Поверните направо и ", "back": "Развернитесь и "}[turn]
                text = f"{pre}{how} ≈{l} м до точки «{nb['name']}»."
                text = text[0].upper() + text[1:]
            prev = vec
        if dtype in ("blind", "cognitive"):
            text += f" Ориентир: {nb['landmark']}."
        steps.append(("move", b, text))
        if b in route["stops"]:
            steps.append(("action", b, STOP_TEXT[route["stops"][b]].format(gate=b, place=nb["name"])))
    return steps
