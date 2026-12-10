@echo off
setlocal
if "%~1"=="" (
  echo Usage: start-version2-lender.cmd --ip ^<borrower-ip^> --lender-ip ^<lender-ip^> [--kafka-ip ^<lender-kafka-host^>]
  echo Set VERSION2_FIX_COUNTERPARTY_ID, VERSION2_FIX_ORGANIZATION_ID, and VERSION2_FIX_COMP_ID first.
  exit /b 1
)
call "%~dp0start-lender.cmd" --version2-borrower %*
exit /b %ERRORLEVEL%
