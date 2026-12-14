@echo off
REM Starts the dedicated Ape Tag server. Set GODOT to your godot.exe path if it isn't on PATH.
cd /d "%~dp0"
if "%GODOT%"=="" set GODOT=godot
"%GODOT%" --headless --xr-mode off --path . -- --server %*
