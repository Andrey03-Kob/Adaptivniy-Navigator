"""Пульт диспетчера: изменения по рейсам и рассылка уведомлений пассажирам."""
from fastapi import APIRouter

from ..schemas import GateChange
from .common import action, result

router = APIRouter(prefix="/api/flights", tags=["Рейсы"])


@router.post("/{fid}/gate", summary="Сменить выход на посадку")
def change_gate(fid: int, body: GateChange):
    with action() as s:
        s.flight_action(fid, "gate", body.gate)
    return result()


@router.post("/{fid}/delay", summary="Задержать рейс на 30 минут")
def delay(fid: int):
    with action() as s:
        s.flight_action(fid, "delay")
    return result()


@router.post("/{fid}/boarding", summary="Объявить посадку")
def boarding(fid: int):
    with action() as s:
        s.flight_action(fid, "boarding")
    return result()


@router.post("/{fid}/cancel", summary="Отменить рейс")
def cancel(fid: int):
    with action() as s:
        s.flight_action(fid, "cancel")
    return result()
