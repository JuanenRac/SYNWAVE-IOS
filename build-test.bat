@echo off
REM SYNWAVE-IOS - written by SYNWAVE-DOCS/tools/sync_ci_tools.py
REM Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
cd /d "%~dp0"
python tools/synwave_ci_validate.py
if errorlevel 1 exit /b 1
swift build
if errorlevel 1 exit /b 1
swift test
if errorlevel 1 exit /b 1
