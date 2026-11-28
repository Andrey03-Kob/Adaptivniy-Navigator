"""Один запуск = база + приложение + сайт.

    python start_all.py            подготовить базу (если нужно) и запустить всё
    python start_all.py --db-only  только подготовить базу

Что делает по шагам:
  1. Ищет PostgreSQL на компьютере (порты 5432-5435) и программу psql.
  2. Если база ovz_airport уже готова — ничего не трогает и пароль не спрашивает.
  3. Если базы нет или в ней нет личных кабинетов — создаёт/дополняет её из db/sql
     (пароль пользователя postgres спрашивает один раз и запоминает на этом компьютере).
  4. Передаёт адрес базы приложению и сайту (OVZ_DATABASE_URL) и запускает run_local.py.
"""
import getpass
import glob
import os
import shutil
import socket
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SQL = ROOT / "db" / "sql"
SAVED = ROOT / "db" / ".postgres_password"        # лежит только на этом компьютере
DB, APP_USER, APP_PASS = "ovz_airport", "ovz", "ovz_demo"
PORTS = (5432, 5433, 5434, 5435)
FILES_NEW = ["01_schema.sql", "02_reference_data.sql", "03_generate_data.sql", "05_accounts.sql", "06_app_role.sql"]
FILES_UPDATE = ["05_accounts.sql", "06_app_role.sql"]


def say(text=""):
    print(text, flush=True)


def stop(text):
    say()
    say("  " + text.replace("\n", "\n  "))
    say()
    if os.name == "nt" and sys.stdin.isatty():
        input("  Нажмите Enter, чтобы закрыть окно...")
    sys.exit(1)


# ---------------------------------------------------------------- поиск psql и сервера
def find_psql():
    exe = shutil.which("psql")
    if exe:
        return exe
    masks = []
    for base in (os.environ.get("ProgramFiles"), os.environ.get("ProgramFiles(x86)"), r"C:\Program Files"):
        if base:
            masks += [os.path.join(base, "PostgreSQL", "*", "bin", "psql.exe"),
                      os.path.join(base, "pgAdmin 4", "runtime", "psql.exe"),
                      os.path.join(base, "pgAdmin 4", "*", "runtime", "psql.exe")]
    masks += ["/usr/lib/postgresql/*/bin/psql", "/opt/homebrew/opt/postgresql*/bin/psql",
              "/Applications/Postgres.app/Contents/Versions/*/bin/psql"]
    found = sorted({p for m in masks for p in glob.glob(m)})
    return found[-1] if found else None          # самая новая версия


def port_open(port):
    with socket.socket() as s:
        s.settimeout(1)
        return s.connect_ex(("127.0.0.1", port)) == 0


class Pg:
    def __init__(self, psql):
        self.psql = psql
        self.port = None

    def run(self, user, password, db, *, sql=None, file=None):
        env = dict(os.environ, PGCLIENTENCODING="UTF8", PGCONNECT_TIMEOUT="5", PGPASSWORD=password or "")
        cmd = [self.psql, "-X", "-w", "-h", os.environ.get("PGHOST", "127.0.0.1"), "-p", str(self.port),
               "-U", user, "-d", db, "-q", "-t", "-A", "-v", "ON_ERROR_STOP=1"]
        cmd += ["-c", sql] if sql is not None else ["-f", str(file)]
        r = subprocess.run(cmd, env=env, capture_output=True, text=True, encoding="utf-8", errors="replace")
        return r.returncode, r.stdout.strip(), r.stderr.strip()


def app_ready(pg):
    """База уже готова: под пользователем приложения видны таблицы личных кабинетов."""
    rc, out, _ = pg.run(APP_USER, APP_PASS, DB, sql="SELECT to_regclass('ovz.accounts') IS NOT NULL AND to_regclass('ovz.passengers') IS NOT NULL")
    return rc == 0 and out == "t"


def admin_password(pg):
    """Пароль postgres: из сохранённого файла, из окружения, без пароля — или спрашиваем один раз."""
    tried = []
    if os.environ.get("PGPASSWORD"):
        tried.append(os.environ["PGPASSWORD"])
    if SAVED.is_file():
        tried.append(SAVED.read_text(encoding="utf-8").strip())
    tried += ["", "postgres"]
    for pw in tried:
        if pg.run("postgres", pw, "postgres", sql="SELECT 1")[0] == 0:
            return pw
    say("  Нужен пароль пользователя postgres — тот, что вы задали при установке PostgreSQL.")
    say("  Он спрашивается один раз и запоминается на этом компьютере (файл db\\.postgres_password).")
    for _ in range(3):
        pw = getpass.getpass("  Пароль postgres (вводимые символы не видны): ")
        rc, _, err = pg.run("postgres", pw, "postgres", sql="SELECT 1")
        if rc == 0:
            try:
                SAVED.write_text(pw, encoding="utf-8")
            except OSError:
                pass
            return pw
        say("  Пароль не подошёл, попробуйте ещё раз.")
    stop("Пароль не подошёл три раза.\nЕсли забыли пароль — запустите «db\\Сбросить пароль PostgreSQL.bat».")


def prepare_db(pg):
    if app_ready(pg):
        say("  База ovz_airport уже готова — пароль не нужен.")
        return
    pw = admin_password(pg)
    rc, out, err = pg.run("postgres", pw, "postgres", sql=f"SELECT 1 FROM pg_database WHERE datname='{DB}'")
    if rc != 0:
        stop("Не удалось подключиться к PostgreSQL:\n" + err)
    if out != "1":
        say("  Создаю базу ovz_airport...")
        rc, _, err = pg.run("postgres", pw, "postgres", sql=f"CREATE DATABASE {DB}")
        if rc != 0:
            stop("Не удалось создать базу:\n" + err)
    rc, out, _ = pg.run("postgres", pw, DB, sql="SELECT to_regclass('ovz.passengers') IS NOT NULL")
    files = FILES_UPDATE if out == "t" else FILES_NEW
    say("  " + ("Добавляю личные кабинеты (данные не удаляются)..." if files is FILES_UPDATE
                else "Создаю таблицы, справочники и 1000 тестовых пассажиров (около минуты)..."))
    for name in files:
        rc, _, err = pg.run("postgres", pw, DB, file=SQL / name)
        if rc != 0:
            stop(f"Ошибка в файле {name}:\n{err}")
    if not app_ready(pg):
        stop("База создана, но пользователь приложения (ovz) не может в неё войти.\n"
             "Проверьте, что в pg_hba.conf разрешён вход по паролю для 127.0.0.1.")
    say("  Готово.")


def main():
    db_only = "--db-only" in sys.argv
    say("=" * 60)
    say("  Доступный аэропорт: подготовка базы данных")
    say("=" * 60)
    psql = find_psql()
    if not psql:
        stop("Не найдена программа psql (она ставится вместе с PostgreSQL).\n"
             "Скачайте PostgreSQL с postgresql.org (раздел Download, Windows), установите\n"
             "и запустите этот файл ещё раз.")
    pg = Pg(psql)
    pg.port = next((p for p in PORTS if port_open(p)), None)
    if pg.port is None:
        stop("PostgreSQL не запущен. Откройте «Службы» (Win+R, services.msc),\n"
             "найдите postgresql-x64-... и нажмите «Запустить». Потом повторите.")
    say(f"  PostgreSQL найден, порт {pg.port}.")
    prepare_db(pg)
    os.environ["OVZ_DATABASE_URL"] = f"postgresql://{APP_USER}:{APP_PASS}@127.0.0.1:{pg.port}/{DB}"
    if db_only:
        say("  База подключена. Запустите «ЗАПУСТИТЬ ВСЁ.bat», чтобы открыть приложение и сайт.")
        if os.name == "nt" and sys.stdin.isatty():
            input("  Нажмите Enter, чтобы закрыть окно...")
        return
    os.environ["OVZ_OPEN_SITE"] = "1"
    say("  Запускаю приложение и сайт...")
    sys.exit(subprocess.call([sys.executable, str(ROOT / "run_local.py")]))


if __name__ == "__main__":
    main()
