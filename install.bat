@echo off
setlocal
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" -RunTests
set RESULT=%ERRORLEVEL%
echo.
if "%RESULT%"=="0" (
    echo Installation completed successfully.
) else (
    echo Installation failed. See the install log in the project folder.
)
pause
exit /b %RESULT%
