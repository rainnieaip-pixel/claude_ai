@echo off
REM Super Underwriter Offline AI - local launcher
REM No internet connection, cloud AI, or external API is used by this script.
REM Starts an optional local FinRobot service, a local static file server,
REM then opens the application in the default browser.

setlocal
set "APPDIR=%~dp0"
set PORT=43127
set FINROBOT_PORT=8765

if exist "%APPDIR%finrobot\finrobot.exe" (
    echo Starting FinRobot local service on 127.0.0.1:%FINROBOT_PORT% ...
    start "FinRobot" /D "%APPDIR%finrobot" "%APPDIR%finrobot\finrobot.exe"
) else (
    echo FinRobot executable not found in "%APPDIR%finrobot\" - continuing without it.
)

echo Starting local static server on 127.0.0.1:%PORT% ...
start "Super Underwriter Server" powershell -NoExit -ExecutionPolicy Bypass -File "%APPDIR%server.ps1" -Root "%APPDIR%" -Port %PORT%

timeout /t 2 >nul
start "" "http://127.0.0.1:%PORT%/index.html"

echo.
echo Super Underwriter Offline AI is starting in your default browser.
echo Close the "Super Underwriter Server" window to stop the local server.
endlocal
