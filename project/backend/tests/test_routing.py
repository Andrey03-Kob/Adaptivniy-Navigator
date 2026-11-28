"""Проверки алгоритма маршрутов под разные типы ОВЗ."""
import pytest

from app.data.categories import DISABILITIES
from app.data.terminals import GATES, NODES, PLACES, STARTS
from app.services.instructions import instructions
from app.services.routing import plan_route, plan_to_place

CATS = list(DISABILITIES)


@pytest.mark.parametrize("dtype", CATS)
@pytest.mark.parametrize("start", STARTS)
def test_every_gate_reachable(dtype, start):
    for gate in GATES:
        r = plan_route(start, [], gate, dtype)
        assert r is not None, f"{dtype}: нет пути {start} → {gate}"
        assert r["path"][0] == start and r["path"][-1] == gate
        assert r["minutes"] > 0


@pytest.mark.parametrize("start", STARTS)
def test_wheelchair_never_uses_stairs_or_escalators(start):
    for gate in GATES:
        r = plan_route(start, [], gate, "wheelchair")
        kinds = {t for _a, _b, t, _l in r["legs"]}
        assert not kinds & {"stairs", "escalator", "narrow"}, f"{start} → {gate}: {kinds}"


@pytest.mark.parametrize("gate", list(GATES))
def test_mandatory_stages_in_order(gate):
    r = plan_route("aex_S", [], gate, "deaf")
    order = [r["stops"][n] for n in r["path"] if n in r["stops"]]
    expected = ["checkin"] + (["passport"] if GATES[gate][1] else []) + ["security", "gate"]
    assert order == expected


def test_passed_stages_are_skipped():
    full = plan_route("aex_S", [], "C35", "deaf")
    short = plan_route("aex_S", ["checkin", "passport", "security"], "C35", "deaf")
    assert set(short["stops"].values()) == {"gate"}
    assert short["meters"] <= full["meters"]


def test_slower_category_takes_longer():
    fast = plan_route("aex_S", [], "B14", "deaf")["minutes"]
    slow = plan_route("aex_S", [], "B14", "elderly")["minutes"]
    assert slow > fast


@pytest.mark.parametrize("place", list(PLACES))
@pytest.mark.parametrize("dtype", CATS)
def test_places_reachable(place, dtype):
    r = plan_to_place("D_ent", place, dtype)
    assert r is not None and r["path"][-1] in PLACES[place][1]


def test_instructions_are_text():
    r = plan_route("aex_N", [], "D22", "blind")
    steps = instructions(r, "blind")
    assert steps and all(isinstance(t, str) and t for _k, _n, t in steps)
    assert all(n in NODES for _k, n, _t in steps if n)
