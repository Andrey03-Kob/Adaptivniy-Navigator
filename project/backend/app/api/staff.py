"""Вызовы SOS и рабочее место сотрудника аэропорта."""
from fastapi import APIRouter

from ..schemas import CardScan, StaffSelect
from .common import action, result

router = APIRouter(prefix="/api", tags=["Сотрудники и SOS"])


@router.post("/sos", status_code=201, summary="Пассажир вызывает помощь – ближайший свободный сотрудник")
def call_sos():
    with action() as s:
        s.call_sos()
    return result()


@router.post("/sos/{sid}/accept", summary="Сотрудник принял вызов")
def accept_sos(sid: int):
    with action() as s:
        s.accept_sos(sid)
    return result()


@router.post("/sos/{sid}/resolve", summary="Помощь оказана, вызов закрыт")
def resolve_sos(sid: int):
    with action() as s:
        s.resolve_sos(sid)
    return result()


@router.post("/staff/select", summary="Выбрать сотрудника (роль определяет, какие данные он видит)")
def select_staff(body: StaffSelect):
    with action() as s:
        s.select_staff(body.index)
    return result()


@router.post("/staff/scan", summary="Сотрудник сканирует карту пассажира (доступ пишется в журнал)")
def scan_card(body: CardScan):
    with action() as s:
        s.scan_card(body.code)
    return result()
