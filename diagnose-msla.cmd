@echo off
setlocal
if "%~1"=="" if "%~2"=="" (
  echo Usage: diagnose-msla.cmd ^<lender-ip^> ^<borrower-ip^>
  exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0diagnose-msla.ps1" -LenderIp "%~1" -BorrowerIp "%~2"
exit /b %ERRORLEVEL%
