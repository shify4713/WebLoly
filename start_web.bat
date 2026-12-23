@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo Starting local LOLY SHOP web admin...
echo Open localhost:8765 in your browser.
where python >nul 2>nul
if %errorlevel%==0 (
    python -m http.server 8765 --bind 127.0.0.1
    goto :end
)
where py >nul 2>nul
if %errorlevel%==0 (
    py -3 -m http.server 8765 --bind 127.0.0.1
    goto :end
)
echo Python not found. Install Python 3 from python.org and check "Add to PATH".
pause
:end
