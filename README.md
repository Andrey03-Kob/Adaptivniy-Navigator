# Доступный аэропорт — Адаптивный навигатор и Цифровой паспорт пассажира с ОВЗ

Учебный проект для аэропорта Шереметьево (МАДИ). Не является официальным сервисом аэропорта.
Номера выходов и расположение служб на схеме иллюстративные.

Проект разделён на **бэкенд** (Python, FastAPI, REST API) и **фронтенд** (HTML, CSS, JavaScript).
Каждая часть работает в своём Docker-контейнере, оба контейнера поднимаются одной командой
через docker-compose. **Файлов .env нет**: у всех настроек есть значения по умолчанию в
`backend/app/config.py`, а для Docker они записаны в `docker-compose.yml` в разделе `environment`.

## Структура

```
ovz-airport/
├── docker-compose.yml          запуск двух контейнеров: backend + frontend
├── run_local.py                запуск без Docker (для проверки на своём компьютере)
├── backend/                    СЕРВЕРНАЯ ЧАСТЬ
│   ├── Dockerfile
│   ├── requirements.txt        fastapi, uvicorn, segno, tzdata
│   ├── requirements-dev.txt    + pytest, httpx для тестов
│   ├── app/
│   │   ├── main.py             создание приложения FastAPI, подключение маршрутов
│   │   ├── config.py           настройки (значения по умолчанию + переменные окружения)
│   │   ├── schemas.py          схемы входных данных (Pydantic)
│   │   ├── api/                REST API — маршруты (контроллеры)
│   │   │   ├── meta.py         /api/health, /api/meta, /api/state, QR-код
│   │   │   ├── passengers.py   цифровой паспорт: создание, выбор пассажира
│   │   │   ├── navigation.py   навигатор: откуда, куда, шаг, сброс
│   │   │   ├── staff.py        SOS, рабочее место сотрудника
│   │   │   ├── flights.py      пульт диспетчера: выход, задержка, посадка, отмена
│   │   │   └── common.py       общие функции: блокировка, ошибки → HTTP-коды
│   │   ├── services/           бизнес-логика
│   │   │   ├── routing.py      граф терминалов, алгоритм Дейкстры, расчёт времени
│   │   │   ├── instructions.py пошаговые подсказки «поверните налево…»
│   │   │   └── store.py        хранилище: пассажиры, рейсы, уведомления, вызовы, журнал доступа
│   │   └── data/               справочные данные
│   │       ├── terminals.py    терминалы B, C, D, E, F и узел S: этажи, проходы, лифты, выходы
│   │       ├── decor.py        оформление планов терминалов (зоны, значки)
│   │       ├── categories.py   категории ОВЗ, правила маршрутов, роли сотрудников (ФЗ-152)
│   │       └── demo.py         демонстрационные рейсы, пассажиры, сотрудники
│   └── tests/                  автотесты (pytest)
│       ├── test_routing.py     маршруты: коляска без лестниц, этапы по порядку, все выходы достижимы
│       └── test_api.py         REST API: навигатор, профиль, SOS, сотрудник, диспетчер
└── frontend/                   КЛИЕНТСКАЯ ЧАСТЬ
    ├── Dockerfile              nginx, раздаёт статику
    ├── nginx.conf              /api/* пересылается в контейнер backend
    ├── index.html
    ├── css/style.css
    └── js/
        ├── api.js              клиент REST API (все запросы к серверу — только здесь)
        ├── renderers.js        отрисовка схем терминалов в SVG
        └── app.js              экраны: мой рейс, навигатор, паспорт, уведомления, сотрудник, диспетчер
```

Как это работает вместе:

```
 браузер ──► http://localhost:8080 ──► контейнер frontend (nginx)
                                          │  index.html, css, js
                                          │
                                          └─ /api/... ──► контейнер backend (FastAPI :8000)
                                                               └─ том ovz-data: профили пассажиров
```

## Запуск в Docker

Нужен установленный Docker Desktop (Windows / macOS) или Docker Engine (Linux).

```
cd ovz-airport
docker compose up --build
```

После сборки откройте:

- приложение — http://localhost:8080
- документация API (Swagger) — http://localhost:8000/docs

Остановить: `Ctrl+C`, затем `docker compose down`.
Созданные профили пассажиров хранятся в томе `ovz-data` и не пропадают при перезапуске;
удалить их вместе с томом: `docker compose down -v`.

## Запуск без Docker

Нужен Python 3.10 или новее.

```
cd ovz-airport
pip install -r backend/requirements.txt
python run_local.py
```

Бэкенд сам отдаст фронтенд, окно приложения откроется автоматически (http://127.0.0.1:8000).

Можно запустить только сервер, как это обычно делают при разработке:

```
cd backend
uvicorn app.main:app --reload
```

## Тесты

```
cd backend
pip install -r requirements-dev.txt
pytest
```

## REST API

| Метод | Адрес | Что делает |
|---|---|---|
| GET  | /api/health | проверка, что сервер работает |
| GET  | /api/meta | схема терминалов и справочники |
| GET  | /api/state | текущее состояние для интерфейса |
| GET  | /api/passengers/{код}/qr.svg | QR-код цифровой карты |
| POST | /api/passengers | создать цифровой паспорт |
| POST | /api/session/passenger | выбрать пассажира |
| POST | /api/navigation/start | откуда начинаем путь |
| POST | /api/navigation/destination | куда идём: gate, help, wc, aex |
| POST | /api/navigation/step | следующий шаг (имитация BLE-маяка) |
| POST | /api/navigation/reset | вернуться в начало |
| POST | /api/sos | вызов помощи |
| POST | /api/sos/{id}/accept, /resolve | сотрудник принял / закрыл вызов |
| POST | /api/staff/select | выбрать сотрудника (роль) |
| POST | /api/staff/scan | сканировать карту пассажира |
| POST | /api/flights/{id}/gate, /delay, /boarding, /cancel | действия диспетчера |

Ошибки возвращаются с кодами 400 (неверные данные) и 404 (не найдено) и текстом в поле `detail`.

## Настройки

| Переменная | По умолчанию | Назначение |
|---|---|---|
| OVZ_TIMEZONE | Europe/Moscow | часовой пояс аэропорта |
| OVZ_DATA_DIR | backend/storage (в Docker /data) | где хранятся профили |
| OVZ_SERVE_FRONTEND | 1 (в Docker 0) | отдавать ли фронтенд из бэкенда |
| OVZ_CORS_ORIGINS | * | разрешённые адреса фронтенда |
| OVZ_STAFF_SPEED | 1.4 | скорость сотрудника, м/с |
| OVZ_BOARDING_BEFORE_DEP | 40 | начало посадки, мин до вылета |
| OVZ_TRAIN_RIDE_SEC / OVZ_TRAIN_WAIT_SEC | 240 / 180 | межтерминальный поезд |
