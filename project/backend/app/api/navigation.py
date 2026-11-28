"""Адаптивный навигатор: точка старта, пункт назначения, движение по маршруту."""
from fastapi import APIRouter

from ..schemas import Destination, StartPoint
from .common import action, result

router = APIRouter(prefix="/api/navigation", tags=["Навигатор"])


@router.post("/start", summary="Задать, откуда пассажир начинает путь")
def set_start(body: StartPoint):
    with action() as s:
        s.set_start(body.node)
    return result()


@router.post("/destination", summary="Куда идем: к выходу, в справку, в туалет, к аэроэкспрессу")
def set_destination(body: Destination):
    with action() as s:
        s.set_destination(body.dest)
    return result()


@router.post("/step", summary="Имитация маяка: пассажир дошел до следующей точки")
def step():
    with action() as s:
        s.step()
    return result()


@router.post("/reset", summary="Вернуть пассажира в точку старта")
def reset():
    with action() as s:
        s.reset_route()
    return result()
