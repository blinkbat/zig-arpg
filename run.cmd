@echo off
setlocal
set "run_log=%TEMP%\wanderer-run-%RANDOM%-%RANDOM%.log"
call "%~dp0build.cmd" run -Doptimize=ReleaseFast %* >"%run_log%" 2>&1
set "result=%errorlevel%"
if not "%result%"=="0" (
    type "%run_log%"
    echo Wanderer launch log: "%run_log%"
) else (
    del "%run_log%"
    start "" /b /belownormal cmd /c ""%~dp0build.cmd" -Doptimize=ReleaseFast" <nul >nul 2>&1
)
exit /b %result%
