@echo off
setlocal
cd /d "%~dp0"
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "GENSCRIPT=%~dp0GenLicenseX_v1.0.0.ps1"

if not exist "%PS%" (
    echo [GenLicenseX] No se encontro Windows PowerShell 5.1.
    pause
    exit /b 1
)

if not exist "%GENSCRIPT%" (
    echo [GenLicenseX] No se encontro GenLicenseX_v2.4.0.ps1.
    pause
    exit /b 1
)

start "" "%PS%" -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%GENSCRIPT%"
exit /b 0
