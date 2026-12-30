@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo ================================================
echo   正在启动《技能范围优化体验 Demo》...
echo ================================================
start "" "%~dp0tools\godot\Godot_v4.4.1-stable_win64.exe" --path "%~dp0game" res://scenes/SkillRangeDemo.tscn
