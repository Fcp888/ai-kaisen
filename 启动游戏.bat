@echo off
chcp 65001 >nul
set ROOT=%~dp0
echo ================================================
echo   正在启动《AI娘化3D角斗场》原生客户端...
echo ================================================
if exist "%ROOT%build\AI娘化3D角斗场.exe" (
    start "" "%ROOT%build\AI娘化3D角斗场.exe"
) else (
    start "" "%ROOT%tools\godot\Godot_v4.4.1-stable_win64.exe" --path "%ROOT%game"
)
