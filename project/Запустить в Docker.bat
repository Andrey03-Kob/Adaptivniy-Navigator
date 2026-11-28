@echo off
chcp 65001 >nul
title Доступный аэропорт - Docker
cd /d "%~dp0"

where docker >nul 2>nul
if errorlevel 1 (
  echo.
  echo  Docker не найден. Установите Docker Desktop с сайта docker.com,
  echo  запустите его и дождитесь надписи "Engine running".
  echo  Или запустите приложение файлом "Запустить.bat" - там Docker не нужен.
  echo.
  pause
  exit /b
)

echo  Собираю и запускаю контейнеры (первый раз - несколько минут)...
docker compose up --build -d
if errorlevel 1 (
  echo.
  echo  Ошибка. Проверьте, что Docker Desktop запущен.
  pause
  exit /b
)
timeout /t 3 >nul
start "" http://localhost:8080
start "" http://localhost:8000/docs
echo.
echo  Готово:
echo    приложение       - http://localhost:8080
echo    документация API - http://localhost:8000/docs
echo.
echo  Чтобы остановить, нажмите любую клавишу в этом окне.
pause >nul
docker compose down
