@echo off
title Install Zelta Server
setlocal
set "ROOT=%~dp0.."
set "INSTALL_DIR=%LOCALAPPDATA%\Programs\ZeltaServer"
set "SRC_EXE=%ROOT%\releases\ZeltaServer.exe"
if not exist "%SRC_EXE%" set "SRC_EXE=%~dp0dist\ZeltaServer.exe"
if not exist "%SRC_EXE%" (
  echo [ERROR] ZeltaServer.exe not found in releases\ or server\dist\.
  echo Run server\build_exe.bat first.
  pause
  exit /b 1
)
taskkill /F /IM ZeltaServer.exe >nul 2>&1
if not exist "%INSTALL_DIR%" mkdir "%INSTALL_DIR%"
copy /Y "%SRC_EXE%" "%INSTALL_DIR%\ZeltaServer.exe" >nul
copy /Y "%~dp0zelta_logo.ico" "%INSTALL_DIR%\zelta_logo_v3.ico" >nul
copy /Y "%~dp0zelta_logo.png" "%INSTALL_DIR%\zelta_logo.png" >nul
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ws = New-Object -ComObject WScript.Shell;" ^
  "foreach ($p in @([Environment]::GetFolderPath('Desktop') + '\Zelta Server.lnk', $env:APPDATA + '\Microsoft\Windows\Start Menu\Programs\Zelta Server.lnk')) {" ^
  "  $s = $ws.CreateShortcut($p);" ^
  "  $s.TargetPath = '%INSTALL_DIR%\ZeltaServer.exe';" ^
  "  $s.WorkingDirectory = '%INSTALL_DIR%';" ^
  "  $s.IconLocation = '%INSTALL_DIR%\zelta_logo_v3.ico,0';" ^
  "  $s.Description = 'Zelta Server - Offline AI Water Safety Control Center';" ^
  "  $s.Save()" ^
  "}"
ie4uinit.exe -show >nul 2>&1
echo Installed Zelta Server to: %INSTALL_DIR%
echo Desktop and Start Menu shortcuts created.
pause
