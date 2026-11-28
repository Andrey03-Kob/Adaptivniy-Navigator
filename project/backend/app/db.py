"""Подключение к PostgreSQL (база ovz_airport, схема ovz – см. папку db/).

Адрес берется из настройки OVZ_DATABASE_URL (по умолчанию как в db/docker-compose.yml).
Соединение открывается на время одного запроса: для учебного проекта этого достаточно.
"""
import logging
from contextlib import contextmanager

from .config import settings
from .services.errors import DatabaseUnavailable

log = logging.getLogger("ovz.db")

NO_DB = "База данных недоступна. Запустите PostgreSQL (папка db: docker compose up -d) и повторите."


def psycopg_module():
    try:
        import psycopg
    except ImportError as e:
        raise DatabaseUnavailable("Не установлена библиотека psycopg: pip install -r backend/requirements.txt") from e
    return psycopg


@contextmanager
def session():
    """Соединение с базой. Если все прошло хорошо – сохраняет изменения, при ошибке – откатывает."""
    psycopg = psycopg_module()
    from psycopg.rows import dict_row
    try:
        with psycopg.connect(settings.database_url, row_factory=dict_row, connect_timeout=5,
                             options="-c search_path=ovz,public") as conn:
            yield conn
    except (psycopg.OperationalError, psycopg.InterfaceError) as e:
        log.warning("PostgreSQL недоступен: %s", e)
        raise DatabaseUnavailable(NO_DB) from e


def is_available() -> bool:
    try:
        with session() as conn:
            conn.execute("SELECT 1")
        return True
    except DatabaseUnavailable:
        return False
