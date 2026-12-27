# 手机端适配与 Android APK 打包指南（v0.11.2）

本项目自 **v0.11.2** 起内置原生手机横屏适配与多指触控系统，手机与电脑连入同一 WiFi / 手机热点即可直接跨端局域网联机（UDP `27890` / 广播发现 `27891`）。

## 已内置的手机端核心适配

1. **多指虚拟摇杆与手游扇形键位（`MobileTouchControls.gd`）**
   - 严格按 `InputEventScreenTouch.index` 隔离手指：左手拖拽虚拟摇杆 360° 走位（含 `0.15` 防抖死区）的同时，右手可并发点击右下角普攻 / Q / E / R / F 圆形技能盘及外圈「闪避 / 跳跃 / 锁敌 / 切目标」副按钮，右半屏空白区单指滑动微调视角。
   - **电脑上也能直接预览和试玩手游模式**：打开【设置】→【手机触控按键】切换为「始终开启（含PC预览）」，即可直接用鼠标拖摇杆、点技能体验完整手游 HUD。
2. **刘海屏 / 挖孔屏 / 手势条 SafeArea 自动安全区**
   - `MainMenu.gd` 与 `HUD.gd` 自动读取 `DisplayServer.get_display_safe_area()`，横屏挖孔屏、圆角屏与底部手势条自动内缩避让；桌面窗口下内缩为 `0px`，不改变 PC 布局。
3. **手机 GPU 专用渲染与性能配置**
   - `project.godot` 已配置 `window/handheld/orientation=0`（强制横屏）、`window/stretch/mode="canvas_items"` + `aspect="expand"`（自适应 `16:9 / 19.5:9 / 20:9` 全面屏）、`rendering/renderer/rendering_method.mobile="mobile"`（移动端自动启用 Tile-Based Mobile Vulkan 渲染器，PC 端保持 Forward+ 满画质）与 `import_etc2_astc=true` 纹理压缩。
   - 手机若需进一步提帧省电，可在【设置】中打开「流畅画质（核显推荐）」。
4. **Android 导出预设（`game/export_presets.cfg` `[preset.1]`）**
   - 已预配置 `arm64-v8a`、沉浸式横屏全屏、`ETC2/ASTC` 纹理压缩与包名 `com.aikaisen.arena`。

## 如何在本机导出 Android `.apk`

本机当前自带便携版 Godot 4.4.1 与 Windows 导出模板；如需生成手机安装用的 `.apk`，只需一次性配置以下三项（免费开源工具）：

1. **安装 OpenJDK 17**（如 Temurin JDK 17），记录 `JAVA_HOME`。
2. **安装 Android SDK Command-line Tools / Android Studio**（装好 `platform-tools`、`build-tools;34.0.0`、`platforms;android-34`）。
3. **拉取 Godot 4.4.1 官方 Android 导出模板**（放入 `%APPDATA%\Godot\export_templates\4.4.1.stable\`：`android_debug.apk`、`android_release.apk`、`android_source.zip`）。
4. 在 Godot 4.4.1 编辑器（或命令行）中配置好 JDK 与 Android SDK 路径后，运行：
   ```powershell
   tools\godot\Godot_v4.4.1-stable_win64_console.exe --headless --path game --export-debug "Android" "../build/AI_Kaisen_Android.apk"
   ```
   即可直接生成 `build\AI_Kaisen_Android.apk` 并传到手机安装开玩！
