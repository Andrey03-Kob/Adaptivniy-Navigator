"""Настройки приложения.

Файлов .env нет: у каждой настройки есть значение по умолчанию прямо здесь,
а при запуске в Docker значения задаются в docker-compose.yml (раздел environment).
"""
import os
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

BASE_DIR = Path(__file__).resolve().parent.parent          # папка backend/


def _env(name, default):
    return os.environ.get(name, default)


@dataclass(frozen=True)
class Settings:
    app_title: str = _env("OVZ_APP_TITLE", "Доступный аэропорт – API")
    timezone: str = _env("OVZ_TIMEZONE", "Europe/Moscow")
    data_dir: Path = Path(_env("OVZ_DATA_DIR", str(BASE_DIR / "storage")))
    # папка с фронтендом: при локальном запуске без Docker бэкенд может отдавать его сам
    frontend_dir: Path = Path(_env("OVZ_FRONTEND_DIR", str(BASE_DIR.parent / "frontend")))
    serve_frontend: bool = _env("OVZ_SERVE_FRONTEND", "1") == "1"
    cors_origins: list = field(default_factory=lambda: _env("OVZ_CORS_ORIGINS", "*").split(","))
    staff_speed: float = float(_env("OVZ_STAFF_SPEED", "1.4"))           # м/с – сотрудник идет на вызов SOS
    boarding_before_dep: int = int(_env("OVZ_BOARDING_BEFORE_DEP", "40"))  # мин до вылета, когда начинается посадка
    train_ride_sec: int = int(_env("OVZ_TRAIN_RIDE_SEC", "240"))         # межтерминальный поезд: в пути
    train_wait_sec: int = int(_env("OVZ_TRAIN_WAIT_SEC", "180"))         # межтерминальный поезд: ожидание
    # PostgreSQL: личные кабинеты и цифровые паспорта хранятся в базе ovz_airport (папка db/)
    database_url: str = _env("OVZ_DATABASE_URL", "postgresql://ovz:ovz_demo@localhost:5432/ovz_airport")
    session_days: int = int(_env("OVZ_SESSION_DAYS", "30"))              # сколько дней действует вход

    @property
    def profiles_file(self) -> Path:
        return self.data_dir / "profiles.json"


settings = Settings()


def now() -> datetime:
    """Текущее время в часовом поясе аэропорта (без привязки к поясу сервера)."""
    return datetime.now(ZoneInfo(settings.timezone)).replace(tzinfo=None)
