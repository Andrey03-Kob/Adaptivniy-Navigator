"""Точка входа бэкенда: создает приложение FastAPI и подключает маршруты.

Запуск без Docker (из папки backend):
    uvicorn app.main:app --reload
Документация API откроется по адресу http://127.0.0.1:8000/docs
"""
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from .api import auth, flights, meta, navigation, passengers, staff
from .config import settings
from .services.store import current_client

app = FastAPI(
    title=settings.app_title,
    version="6.0",
    description="Адаптивный навигатор и цифровой паспорт пассажира с ОВЗ (учебный проект, не официальный сервис аэропорта).",
)


class ClientSessionMiddleware:
    """Запоминает, какой браузер сделал запрос (заголовок X-Client-Id), чтобы у каждого было свое состояние:
    вошедший пассажир, маршрут, выбранный сотрудник. Обычный ASGI-слой: значение видно и в обработчиках маршрутов."""

    def __init__(self, asgi_app):
        self.app = asgi_app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        raw = dict(scope["headers"]).get(b"x-client-id", b"")
        token = current_client.set(raw.decode("latin-1")[:64])
        try:
            await self.app(scope, receive, send)
        finally:
            current_client.reset(token)


app.add_middleware(ClientSessionMiddleware)
app.add_middleware(CORSMiddleware, allow_origins=settings.cors_origins, allow_methods=["*"], allow_headers=["*"])

for module in (meta, passengers, auth, navigation, staff, flights):
    app.include_router(module.router)

# Локальный запуск без Docker: бэкенд сам отдает фронтенд.
# В Docker это делает отдельный контейнер nginx, поэтому там OVZ_SERVE_FRONTEND=0.
if settings.serve_frontend and settings.frontend_dir.is_dir():
    app.mount("/", StaticFiles(directory=settings.frontend_dir, html=True), name="frontend")
