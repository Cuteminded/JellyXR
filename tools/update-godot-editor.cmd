@echo off
setlocal
pushd "%~dp0.." || exit /b 1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0update-godot-editor.ps1" %*
set "result=%errorlevel%"
popd
if not "%result%"=="0" echo Godot editor update failed.
pause
exit /b %result%
