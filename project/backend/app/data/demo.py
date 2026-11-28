"""Демонстрационные рейсы, пассажиры и сотрудники."""
from datetime import timedelta

from ..config import now


def demo_flights():
    t = now().replace(second=0, microsecond=0)
    rows = [("SU 1402", "Санкт-Петербург", "B14", 80, "Аэрофлот"), ("DP 405", "Сочи", "D09", 95, "Победа"),
            ("SU 2130", "Стамбул", "C35", 125, "Аэрофлот"), ("SU 1210", "Казань", "B03", 65, "Аэрофлот"),
            ("DP 979", "Ереван", "D22", 110, "Победа")]
    return {i + 1: dict(id=i + 1, number=n, dest=d, gate=g, departure=t + timedelta(minutes=m), status="Регистрация",
                        airline=a) for i, (n, d, g, m, a) in enumerate(rows)}


def demo_passengers():
    def p(code, name, dtype, helps, comm, equip, comp, notes, flight, start):
        return dict(code=code, name=name, dtype=dtype, help=helps, comm=comm, equipment=equip, companion=comp,
                    notes=notes, flight=flight, start=start, location=start, passed=[], demo=True)
    return {
        "OVZ-DEMO01": p("OVZ-DEMO01", "Иван Кузнецов", "wheelchair", ["wheelchair", "boarding", "luggage"], "text",
                        "Собственная электрическая коляска", False, "Нужен амбулифт при посадке", 1, "aex_S"),
        "OVZ-DEMO02": p("OVZ-DEMO02", "Ольга Белова", "blind", ["escort", "security"], "voice",
                        "Собака-проводник (Лайма)", False, "", 3, "aex_N"),
        "OVZ-DEMO03": p("OVZ-DEMO03", "Сергей Волков", "deaf", ["sign"], "vibration", "", True,
                        "Владеет русским жестовым языком", 2, "D_ent"),
        "OVZ-DEMO04": p("OVZ-DEMO04", "Нина Павловна Громова", "elderly", ["escort", "luggage"], "text", "Трость", False,
                        "Копия уведомлений – дочери", 4, "B_ent"),
        "OVZ-DEMO05": p("OVZ-DEMO05", "Артем Соколов", "cognitive", ["escort"], "text", "", True,
                        "Лучше говорить короткими фразами, избегать шумных зон", 5, "aex_S"),
    }


def demo_staff():
    return [dict(name="Анна Смирнова", role="assist", location="B_help"),
            dict(name="Игорь Петров", role="assist", location="D_help"),
            dict(name="Мария Козлова", role="checkin", location="B_chkm"),
            dict(name="Олег Васильев", role="passport", location="C_pas"),
            dict(name="Елена Орлова", role="security", location="D_secm"),
            dict(name="Дмитрий Никитин", role="gate", location="B14")]
