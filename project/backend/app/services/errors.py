"""Ошибки аккаунтов: у каждой есть HTTP-код, по которому ее превратит в ответ слой API."""


class AccountError(Exception):
    status = 400


class ValidationFailed(AccountError):
    status = 400


class Unauthorized(AccountError):
    status = 401


class Conflict(AccountError):
    status = 409


class TooManyAttempts(AccountError):
    status = 429


class DatabaseUnavailable(AccountError):
    status = 503
