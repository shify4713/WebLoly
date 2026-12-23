@echo off
chcp 65001 >nul
cd /d "%~dp0"
where python >nul 2>nul
if %errorlevel%==0 (
    python dump_items.py
) else (
    where py >nul 2>nul
    if %errorlevel%==0 (
        py -3 dump_items.py
    ) else (
        echo Python не найден. Установи Python 3 с сайта python.org и поставь галочку "Add to PATH".
    )
)
echo.
pause
