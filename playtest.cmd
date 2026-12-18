@echo off
setlocal
call "%~dp0_zig.cmd"
python -B "%~dp0tools\playtest.py" %*
exit /b %errorlevel%
