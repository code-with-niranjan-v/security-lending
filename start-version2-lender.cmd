@echo off
setlocal
if not "%~1"=="" (
  call "%~dp0start-lender.cmd" --version2-borrower %*
  exit /b
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0start-version2-lender.ps1"
exit /b %ERRORLEVEL%
