"""Построение маршрута с учетом типа ОВЗ (алгоритм Дейкстры с коэффициентами сложности участков)."""
import heapq
import math

from ..config import settings
from ..data.categories import DISABILITIES
from ..data.terminals import EDGES, NODES, PLACES, VERTICAL_TIME

TRAIN_RIDE_SEC = settings.train_ride_sec
TRAIN_WAIT_SEC = settings.train_wait_sec


ADJ = {n: [] for n in NODES}
for _a, _b, _t, _l in EDGES:
    ADJ[_a].append((_b, _t, _l))
    ADJ[_b].append((_a, _t, _l))


def floor_name(f):
    return "−1 этаж" if f == 0 else f"{f} этаж"


def dijkstra(src, targets, dtype=None):
    cat = DISABILITIES.get(dtype, {})
    rules, chk_pen = cat.get("rules", {}), cat.get("chk_penalty", 0)
    dist, prev, heap = {src: 0.0}, {}, [(0.0, src)]
    while heap:
        d, u = heapq.heappop(heap)
        if d > dist.get(u, math.inf):
            continue
        if u in targets:
            path, legs = [u], []
            while u in prev:
                p, t, l = prev[u]
                legs.append((p, u, t, l))
                path.append(p)
                u = p
            return path[::-1], legs[::-1]
        for v, t, l in ADJ[u]:
            f = rules.get(t, 1.0)
            if f is None:
                continue
            nv = NODES[v]
            pen = chk_pen if nv.get("stage") == "checkin" and not nv.get("mgn") else 0
            nd = d + l * f + pen
            if nd < dist.get(v, math.inf):
                dist[v], prev[v] = nd, (u, t, l)
                heapq.heappush(heap, (nd, v))
    return None, None


def walking_distance(a, b):
    _, legs = dijkstra(a, {b})
    return sum(l for *_, l in legs) if legs is not None else math.inf


def stages_for(gate):
    return ["checkin"] + (["passport"] if NODES[gate]["intl"] else []) + ["security"]


def _finish(path, legs, stops, dtype, dest_label):
    walk = sum(l for a, b, t, l in legs if t != "train")
    train = any(t == "train" for *_, t, _l in legs)
    extra = sum(VERTICAL_TIME[t] for a, b, t, l in legs if t in VERTICAL_TIME)
    sec = walk / DISABILITIES[dtype]["speed"] + extra + ((TRAIN_RIDE_SEC + TRAIN_WAIT_SEC) if train else 0)
    terms = []
    for n in path:
        t = NODES[n]["t"]
        if not terms or terms[-1] != t:
            terms.append(t)
    return dict(path=path, legs=legs, stops=stops, meters=walk, train=train, terms=terms,
                minutes=max(1, round(sec / 60)) if legs else 0, dest=dest_label)


def plan_route(location, passed, gate, dtype):
    """Маршрут к выходу на посадку через непройденные этапы (регистрация, контроль, досмотр)."""
    T = NODES[gate]["t"]
    remaining = [s for s in stages_for(gate) if s not in passed]
    goals = [{n for n, d in NODES.items() if d.get("stage") == s and d["t"] == T} for s in remaining] + [{gate}]
    path, legs, stops, cur = [location], [], {}, location
    for i, group in enumerate(goals):
        label = remaining[i] if i < len(remaining) else "gate"
        if cur in group:
            stops[cur] = label
            continue
        p, l = dijkstra(cur, group, dtype)
        if p is None:
            return None
        path += p[1:]
        legs += l
        cur = p[-1]
        stops[cur] = label
    return _finish(path, legs, stops, dtype, gate)


def plan_to_place(location, place, dtype):
    label, targets = PLACES[place]
    p, l = dijkstra(location, set(targets), dtype)
    if p is None:
        return None
    return _finish(p, l, {p[-1]: "place"}, dtype, p[-1])


