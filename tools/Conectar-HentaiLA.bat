@echo off
setlocal
cd /d "%~dp0"
where python >nul 2>nul
if %errorlevel%==0 (
  python "%~dp0hentaila_connect.py" %*
) else (
  py -3 "%~dp0hentaila_connect.py" %*
)
pause
