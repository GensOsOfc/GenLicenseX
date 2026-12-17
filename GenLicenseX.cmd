@echo off
setlocal
cd /d "%~dp0"
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "GENSCRIPT=%~dp0GenLicenseX.ps1"

if not exist "%PS%" (
    echo [GenLicenseX] No se encontro Windows PowerShell.
    pause
    exit /b 1
)

if not exist "%GENSCRIPT%" (
    echo [GenLicenseX] No se encontro GenLicenseX.ps1 en esta carpeta.
    pause
    exit /b 1
)

start "" "%PS%" -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%GENSCRIPT%"
exit /b 0
