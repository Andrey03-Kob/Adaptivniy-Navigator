"""Схемы входных данных API (проверяются автоматически средствами FastAPI/Pydantic)."""
from typing import List, Optional, Union

from pydantic import BaseModel, Field


class PassengerSelect(BaseModel):
    code: str = Field(..., examples=["OVZ-DEMO01"])


class StartPoint(BaseModel):
    node: str = Field(..., examples=["aex_S"])


class Destination(BaseModel):
    dest: str = Field(..., examples=["gate", "help", "wc", "aex"])


class StaffSelect(BaseModel):
    index: int = Field(..., ge=0)


class CardScan(BaseModel):
    code: str = Field(..., examples=["OVZ-DEMO01", "demo01"])


class GateChange(BaseModel):
    gate: str = Field(..., examples=["B07"])


class ProfileCreate(BaseModel):
    name: str = ""
    dtype: str = ""
    comm: str = ""
    flight: int = 1
    start: str = "aex_S"
    help: List[str] = []
    equipment: str = ""
    notes: str = ""
    companion: bool = False
    consent: bool = False


class ActionResult(BaseModel):
    state: dict
    created: Optional[str] = None


class RegisterForm(BaseModel):
    """Анкета регистрации. Все поля необязательные на уровне схемы: понятные сообщения об ошибках
    на русском дает services/accounts.py, а не стандартная проверка Pydantic."""
    full_name: str = ""
    birth_date: str = ""                 # 1990-11-02
    gender: str = ""                     # М или Ж
    region: str = ""
    phone: str = Field("", examples=["89255550011"])
    email: str = ""
    dtype: str = Field("", examples=["deaf"])
    disability_group: Optional[Union[int, str]] = None
    group_valid_until: str = ""          # пусто – бессрочно
    comm: str = Field("", examples=["vibration"])
    help: List[str] = []
    equipment: str = ""
    notes: str = ""
    companion: bool = False
    password: str = ""
    password_repeat: Optional[str] = None
    consent_pd: bool = False
    consent_emias: bool = False
    flight: int = 1                      # рейс в демо-приложении
    start: str = "aex_S"                 # откуда пассажир приезжает в аэропорт


class LoginForm(BaseModel):
    phone: str = Field("", examples=["89255550011"])
    password: str = ""
