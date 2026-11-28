@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo  Сейчас Windows спросит разрешение на запуск от имени администратора, нажмите "Да".
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\reset_password.ps1"
