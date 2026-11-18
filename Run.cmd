@echo off
setlocal
for /f "usebackq delims=" %%F in ("%~dp0dev\tools\local-data.txt") do (
  if not exist "%~dp0%%F" (
    echo Run Install.cmd and select GameAnimationSample.uproject to build missing assets.
    exit /b 1
  )
)
if not defined GODOT set "GODOT=%ProgramFiles(x86)%\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
if not exist "%GODOT%" (
  for %%G in (godot.exe) do set "GODOT=%%~$PATH:G"
)
if not exist "%GODOT%" (
  echo Set GODOT to the full path of a Godot 4.8 executable.
  exit /b 1
)
if not exist "%~dp0.godot\global_script_class_cache.cfg" (
  "%GODOT%" --headless --path "%~dp0." --import
  if errorlevel 1 exit /b 1
)
"%GODOT%" --path "%~dp0." %*
