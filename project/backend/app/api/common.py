"""Общие помощники для маршрутов API."""
from contextlib import contextmanager

from fastapi import HTTPException

from ..services.store import BadRequest, NotFound, store

try:
    import segno  # noqa: F401
    QR_AVAILABLE = True
except ImportError:          # без segno приложение работает, просто вместо QR будет код карты
    QR_AVAILABLE = False


def snapshot() -> dict:
    """Полное состояние для интерфейса."""
    st = store.state()
    st["qr"] = QR_AVAILABLE
    return st


@contextmanager
def action():
    """Выполнить действие над хранилищем под блокировкой и перевести ошибки в HTTP-коды."""
    with store.lock:
        try:
            yield store
        except NotFound as e:
            raise HTTPException(status_code=404, detail=str(e))
        except BadRequest as e:
            raise HTTPException(status_code=400, detail=str(e))


def result(**extra) -> dict:
    """Ответ на любое действие: новое состояние + дополнительные поля."""
    with store.lock:
        return dict(state=snapshot(), **extra)
