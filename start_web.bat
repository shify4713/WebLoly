@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo Запуск локальной приватной веб-админки LOLY SHOP...
echo Открой в браузере локальный адрес порта 8765 (localhost:8765).
where python >nul 2>nul
if %errorlevel%==0 (
    python -m http.server 8765 --bind 127.0.0.1
) else (
    where py >nul 2>nul
    if %errorlevel%==0 (
        py -3 -m http.server 8765 --bind 127.0.0.1
    ) else (
        echo Python не найден. Установи Python 3 с сайта python.org.
        pause
    )
)
