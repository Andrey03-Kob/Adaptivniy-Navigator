@echo off
chcp 65001 >nul
title Доступный аэропорт: база + приложение + сайт
cd /d "%~dp0"

set PY=
where py >nul 2>nul && set PY=py
if not defined PY where python >nul 2>nul && set PY=python
if not defined PY (
  echo.
  echo  Python не найден. Установите Python с сайта python.org
  echo  и при установке поставьте галочку "Add python.exe to PATH".
  echo.
  pause
  exit /b
)

%PY% -c "import fastapi, uvicorn, segno, tzdata, psycopg" >nul 2>nul
if errorlevel 1 (
  echo  Первый запуск: устанавливаю нужные библиотеки, это займёт около минуты...
  %PY% -m pip install --disable-pip-version-check -q -r backend\requirements.txt
  if errorlevel 1 (
    echo.
    echo  Не удалось установить библиотеки. Проверьте подключение к интернету.
    pause
    exit /b
  )
)

%PY% start_all.py %*
pause
