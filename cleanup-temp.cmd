@echo off
setlocal
set "ROOT=%~dp0"

if not exist "%ROOT%main.ps1" (
    echo Error: main.ps1 was not found beside this cleanup script.
    pause
    exit /b 1
)
if not exist "%ROOT%mihomo.exe" (
    echo Error: mihomo.exe was not found beside this cleanup script.
    pause
    exit /b 1
)

echo Cleaning temporary Mihomo files from:
echo %ROOT%
echo.

del /q "%ROOT%work\api-test.err.log" 2>nul
del /q "%ROOT%work\api-test.out.log" 2>nul

del /q "%ROOT%runtime\local-debug.out.log" 2>nul
del /q "%ROOT%runtime\repro.out.log" 2>nul
del /q "%ROOT%runtime\verify-start.out.log" 2>nul
del /q "%ROOT%runtime\update.out.log" 2>nul
del /q "%ROOT%runtime\update.err.log" 2>nul

del /q "%ROOT%logs\config-check.out.log" 2>nul
del /q "%ROOT%logs\config-check.err.log" 2>nul

rem Remove the updater directory only when empty; keep any diagnostic files inside it.
if exist "%ROOT%runtime\subscription-updater\" (
    rmdir "%ROOT%runtime\subscription-updater" 2>nul
)

del /q "%ROOT%data\GeoIP.dat.bak" 2>nul
del /q "%ROOT%data\GeoSite.dat.bak" 2>nul
echo.
echo Cleanup finished. Subscription caches and active Mihomo logs were kept.
pause
endlocal
