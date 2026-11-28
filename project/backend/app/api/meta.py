"""Служебные маршруты и справочные данные (схема аэропорта, категории ОВЗ, рейсы)."""
import io

from fastapi import APIRouter, HTTPException, Response

from .. import db
from ..data.categories import COMM_MODES, DISABILITIES, HELP_OPTIONS, VIBRO_NAMES
from ..data.decor import DECOR, ICON_STYLE, ZONE_STYLE, node_icon
from ..data.terminals import (EDGE_NAMES, EDGE_STYLE, EDGES, GATES, NODE_COLORS, NODES, OVERVIEW, PLACES, STARTS,
                              TERM_ORDER, TERMINALS)
from ..services.store import store
from .common import QR_AVAILABLE, snapshot

router = APIRouter(prefix="/api", tags=["Справочники"])


@router.get("/health", summary="Проверка, что сервер жив")
def health():
    return {"status": "ok"}


@router.get("/health/db", summary="Проверка подключения к PostgreSQL")
def health_db():
    # отдельно от /health: сервер считается живым и без базы (демо-часть приложения от нее не зависит)
    return {"status": "ok" if db.is_available() else "unavailable"}


@router.get("/meta", summary="Схема терминалов и справочники для интерфейса")
def meta():
    return dict(
        NODES=NODES, EDGES=EDGES, TERMINALS=TERMINALS, TERM_ORDER=TERM_ORDER, OVERVIEW=OVERVIEW,
        GATES={g: dict(t=t, intl=i) for g, (t, i) in GATES.items()}, STARTS=STARTS,
        PLACES={k: dict(label=v[0], nodes=v[1]) for k, v in PLACES.items()},
        CATS={k: dict(label=v["label"], comm=v["comm"]) for k, v in DISABILITIES.items()},
        COMM_MODES=COMM_MODES, HELP_OPTIONS=HELP_OPTIONS, VIBRO_NAMES=VIBRO_NAMES,
        EDGE_STYLE={k: dict(color=c, dash=",".join(map(str, d)) if d else "", name=EDGE_NAMES[k])
                    for k, (c, d) in EDGE_STYLE.items()},
        NODE_COLORS=NODE_COLORS, DECOR=DECOR, ZONE_STYLE=ZONE_STYLE, ICON_STYLE=ICON_STYLE,
        ICONS={k: node_icon(k) for k in NODES},
        FLIGHTS=[dict(id=f["id"], label=f"{f['number']} → {f['dest']} · терминал {NODES[f['gate']]['t']}")
                 for f in store.flights.values()])


@router.get("/state", summary="Текущее состояние: пассажир, маршрут, уведомления, вызовы")
def state():
    with store.lock:
        return snapshot()


@router.get("/passengers/{code}/qr.svg", summary="QR-код цифровой карты пассажира",
            response_class=Response, responses={200: {"content": {"image/svg+xml": {}}}})
def passenger_qr(code: str):
    if not QR_AVAILABLE:
        raise HTTPException(status_code=501, detail="Библиотека segno не установлена")
    import segno
    with store.lock:
        known = store.ensure_loaded(code)      # после перезапуска сервера пассажир подгружается из базы
    if not known:
        raise HTTPException(status_code=404, detail="Пассажир не найден")
    buf = io.BytesIO()   # полноценный SVG-файл (с xmlns), чтобы браузер показал его в <img>
    segno.make(f"OVZ:{code}", error="m").save(buf, kind="svg", scale=6, dark="#0B1F4B", border=2)
    return Response(buf.getvalue(), media_type="image/svg+xml", headers={"Cache-Control": "no-store"})
