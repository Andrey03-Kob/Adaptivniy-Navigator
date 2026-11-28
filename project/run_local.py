"""Запуск без Docker — для проверки на своём компьютере.

    1) один раз установить зависимости:   pip install -r backend/requirements.txt
    2) запустить:                         python run_local.py

Бэкенд (FastAPI) поднимется на http://127.0.0.1:8000 и сам отдаст фронтенд,
окно приложения откроется автоматически. Остановить — Ctrl+C в этом окне.
"""
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import webbrowser
from pathlib import Path

ROOT = Path(__file__).resolve().parent
HOST = "127.0.0.1"


def port_is_busy(port):
    with socket.socket() as s:
        return s.connect_ex((HOST, port)) == 0


def already_running(port):
    """Приложение уже запущено (например, второй двойной щелчок по «ЗАПУСТИТЬ ВСЁ.bat»)?"""
    import urllib.request
    try:
        with urllib.request.urlopen(f"http://{HOST}:{port}/api/health", timeout=1) as r:
            return r.status == 200
    except OSError:
        return False


PORT = 8000
if port_is_busy(PORT) and not already_running(PORT):
    PORT = next(p for p in range(8001, 8100) if not port_is_busy(p))   # 8000 занят другой программой
URL = f"http://{HOST}:{PORT}/"


def find_browser():
    """Edge или Chrome — чтобы открыть интерфейс отдельным окном без адресной строки."""
    cands = []
    for env in ("PROGRAMFILES(X86)", "PROGRAMFILES", "LOCALAPPDATA"):
        base = os.environ.get(env)
        if base:
            cands += [Path(base, "Microsoft", "Edge", "Application", "msedge.exe"),
                      Path(base, "Google", "Chrome", "Application", "chrome.exe")]
    cands += [Path("/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"),
              Path("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")]
    for c in cands:
        if c.is_file():
            return str(c)
    for name in ("microsoft-edge", "google-chrome", "chromium", "chromium-browser"):
        if shutil.which(name):
            return shutil.which(name)
    return None


def open_window(delay=1.5):
    time.sleep(delay)
    exe = find_browser()
    if exe:
        profile = Path(tempfile.gettempdir(), "ovz_app_window")
        subprocess.Popen([exe, f"--app={URL}", f"--user-data-dir={profile}", "--window-size=1400,900",
                          "--no-first-run", "--no-default-browser-check"])
    else:
        webbrowser.open(URL)
    if os.environ.get("OVZ_OPEN_SITE"):          # «ЗАПУСТИТЬ ВСЁ»: сайт открывается во вкладке браузера
        time.sleep(0.8)
        webbrowser.open(URL + "site/")


def main():
    try:
        import uvicorn  # noqa: F401
        import fastapi  # noqa: F401
    except ImportError:
        print("Не установлены зависимости. Выполните:\n    pip install -r backend/requirements.txt")
        sys.exit(1)
    if already_running(PORT):
        print("Приложение уже запущено — открываю окно.")
        open_window(0)
        return
    sys.path.insert(0, str(ROOT / "backend"))
    os.environ.setdefault("OVZ_FRONTEND_DIR", str(ROOT / "frontend"))
    os.environ.setdefault("OVZ_SERVE_FRONTEND", "1")
    print("=" * 60)
    print("  Доступный аэропорт — запуск без Docker")
    print(f"  Приложение:        {URL}")
    print(f"  Сайт:              {URL}site/")
    print(f"  Документация API:  {URL}docs")
    print("  База данных:       PostgreSQL, адрес в настройке OVZ_DATABASE_URL (см. README)")
    print("  Остановить — Ctrl+C")
    print("=" * 60)
    threading.Thread(target=open_window, daemon=True).start()
    import uvicorn
    uvicorn.run("app.main:app", host=HOST, port=PORT, log_level="warning")


if __name__ == "__main__":
    main()
