@echo off
chcp 65001 >nul
set ROOT=%~dp0
mkdir "%ROOT%build" 2>nul
echo ================================================
echo   正在使用 Godot 4.4.1 导出独立 Windows EXE...
echo   (需先在 Godot 编辑器 -> 管理导出模板 中下载 4.4.1 模板)
echo ================================================
"%ROOT%tools\godot\Godot_v4.4.1-stable_win64_console.exe" --headless --path "%ROOT%game" --export-release "Windows Desktop" "%ROOT%build\AI娘化3D角斗场.exe"
if %errorlevel% equ 0 (
    echo 导出成功！位于 %ROOT%build\AI娘化3D角斗场.exe
) else (
    echo 导出失败，请先打开 Godot 编辑器 -> 编辑器 -> 管理导出模板 -> 下载 4.4.1.stable 模板。
)
pause
