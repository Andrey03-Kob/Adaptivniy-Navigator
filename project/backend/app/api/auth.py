"""Личный кабинет: регистрация, вход, выход, профиль. Данные хранятся в PostgreSQL.

Вход возвращает токен. Сайт и приложение кладут его в localStorage браузера под одним именем
(адреса у них общие), поэтому после входа на сайте приложение открывается уже с выполненным входом.
Токен передается в заголовке  Authorization: Bearer <токен>.
"""
from contextlib import contextmanager
from typing import Optional

from fastapi import APIRouter, Header, HTTPException, Response

from ..schemas import LoginForm, RegisterForm
from ..services import accounts
from ..services.errors import AccountError
from ..services.store import store
from .common import snapshot

router = APIRouter(prefix="/api", tags=["Личный кабинет"])


@contextmanager
def account_errors():
    """Ошибки аккаунтов → HTTP-коды: 400 анкета, 401 вход, 409 телефон занят, 429 много попыток, 503 нет базы."""
    try:
        yield
    except AccountError as e:
        raise HTTPException(status_code=e.status, detail=str(e))


def bearer(authorization: Optional[str]) -> str:
    scheme, _, token = (authorization or "").partition(" ")
    return token.strip() if scheme.lower() == "bearer" else ""


def session_reply(response: Response, profile: dict, token: Optional[str] = None, welcome: bool = False) -> dict:
    """Общий ответ: профиль для показа + новое состояние приложения (пассажир переключен на вошедшего)."""
    response.headers["Cache-Control"] = "no-store"
    with store.lock:
        store.attach_account(profile["app"], welcome=welcome)
        state = snapshot()
    out = dict(profile=profile["public"], state=state)
    if token:
        out["token"] = token
    return out


@router.get("/registration/options", summary="Справочники для формы регистрации")
def registration_options():
    return accounts.options()


@router.post("/auth/register", status_code=201, summary="Регистрация: цифровой паспорт и аккаунт в базе данных")
def register(body: RegisterForm, response: Response):
    with account_errors():
        token, profile = accounts.register(body.model_dump())
    return session_reply(response, profile, token, welcome=True)


@router.post("/auth/login", summary="Вход по телефону и паролю")
def login(body: LoginForm, response: Response):
    with account_errors():
        token, profile = accounts.login(body.phone, body.password)
    return session_reply(response, profile, token)


@router.get("/auth/me", summary="Профиль вошедшего пассажира (по токену)")
def me(response: Response, authorization: Optional[str] = Header(default=None)):
    with account_errors():
        profile = accounts.me(bearer(authorization))
    return session_reply(response, profile)


@router.post("/auth/logout", summary="Выход")
def logout(response: Response, authorization: Optional[str] = Header(default=None)):
    response.headers["Cache-Control"] = "no-store"
    with account_errors():
        code = accounts.logout(bearer(authorization))
    with store.lock:
        if code:
            store.detach_account(code)
        return dict(ok=True, state=snapshot())
