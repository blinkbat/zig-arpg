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
)
exit /b %result%
