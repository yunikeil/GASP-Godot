@echo off
setlocal
cd /d "%~dp0"
if defined GASP_PYTHON goto run
if exist "%~dp0.venv\Scripts\python.exe" (
  set "GASP_PYTHON=%~dp0.venv\Scripts\python.exe"
  goto run
)
for /d %%P in ("%USERPROFILE%\.pyenv\pyenv-win\versions\*") do if exist "%%~fP\python.exe" (
  "%%~fP\python.exe" -B -c "import sys, numpy; sys.exit(sys.version_info < (3,10))" >nul 2>&1
  if not errorlevel 1 (
    set "GASP_PYTHON=%%~fP\python.exe"
    goto run
  )
)
for %%P in (python.exe) do set "GASP_PYTHON=%%~$PATH:P"
:run
if not defined GASP_PYTHON goto missing
"%GASP_PYTHON%" -B -c "import sys; sys.exit(sys.version_info < (3,10))" >nul 2>&1
if errorlevel 1 goto missing
"%GASP_PYTHON%" -B dev\tools\setup_gasp.py "%~1"
if errorlevel 1 goto failed
exit /b 0
:missing
echo Install Python 3.10+ or set GASP_PYTHON to the full path of python.exe.
:failed
pause
exit /b 1
