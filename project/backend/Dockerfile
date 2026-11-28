# ---------- Бэкенд: Python + FastAPI ----------
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    OVZ_DATA_DIR=/data \
    OVZ_SERVE_FRONTEND=0

WORKDIR /srv

# сначала только зависимости — так Docker кэширует этот слой между сборками
COPY requirements.txt .
RUN pip install -r requirements.txt

COPY app ./app

# запускаем не от root; папка /data — для сохранённых профилей пассажиров (том в docker-compose)
RUN useradd --create-home --uid 1000 ovz && mkdir -p /data && chown ovz:ovz /data
USER ovz
VOLUME ["/data"]

EXPOSE 8000

HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=5 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/api/health', timeout=2)"

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
