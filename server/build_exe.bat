@echo off
title Build ZeltaServer.exe
cd /d "%~dp0"
pip install -r requirements-desktop.txt
pyinstaller --noconfirm --onefile --windowed --name ZeltaServer ^
  --icon=zelta_logo.ico ^
  --add-data "zelta_logo.png;." ^
  --add-data "zelta_logo.ico;." ^
  zelta_studio.py
echo.
echo Built: dist\ZeltaServer.exe
pause
