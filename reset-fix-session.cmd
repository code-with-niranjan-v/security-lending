@echo off
setlocal
if "%~1"=="" (
  echo Usage: reset-fix-session.cmd borrower ^| lender
  exit /b 1
)

set "SIDE=%~1"
if /i not "%SIDE%"=="borrower" if /i not "%SIDE%"=="lender" (
  echo Usage: reset-fix-session.cmd borrower ^| lender
  exit /b 1
)

set "STORE=%~dp0fix-adapter-service\runtime\fix\%SIDE%"
if not exist "%STORE%" (
echo No FIX store directory found at "%STORE%"
exit /b 1
)

echo Stopping or closing the %SIDE% FIX adapter window is required before reset.
echo Delete the persisted FIX sequence and message-store files in:
echo   %STORE%
choice /C YN /M "Reset %SIDE% FIX sequence store now"
if errorlevel 2 exit /b 0

for %%F in ("%STORE%\FIX.4.4-*.*") do (
  del /q "%%~fF" >nul 2>&1
)

echo %SIDE% FIX store reset. Restart only this side after the peer is also reset.
exit /b 0
