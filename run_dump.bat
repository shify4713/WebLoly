@echo off
chcp 65001 >nul
cd /d "%~dp0"
where python >nul 2>nul
if %errorlevel%==0 (
    python dump_items.py
    goto :done
)
where py >nul 2>nul
if %errorlevel%==0 (
    py -3 dump_items.py
    goto :done
)
echo Python not found. Install Python 3 from python.org and check "Add to PATH".
:done
echo.
pause
