"""Цифровой паспорт пассажира: создание профиля и выбор текущего пассажира."""
from fastapi import APIRouter

from ..schemas import PassengerSelect, ProfileCreate
from .common import action, result

router = APIRouter(prefix="/api", tags=["Пассажиры"])


@router.post("/passengers", status_code=201, summary="Создать цифровой паспорт пассажира с ОВЗ")
def create_passenger(body: ProfileCreate):
    with action() as s:
        code = s.create_profile(body.model_dump())
    return result(created=code)


@router.post("/session/passenger", summary="Выбрать пассажира, от лица которого работает приложение")
def select_passenger(body: PassengerSelect):
    with action() as s:
        s.select_passenger(body.code)
    return result()
