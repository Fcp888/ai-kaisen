# AI 拟人乱斗 · AI 咒术回战 (`ai-kaisen`)

基于 **Godot 4.4.1** 与 **Blender 4.5.9 LTS** 自动化管线制作的 **原生桌面 3D 格斗小游戏**（100% 离线可玩，支持**局域网 ENet 联机**）。

> 当前为 **v0.9.1**：放射状圆形技能轮盘 HUD（火影 / 异人风格）+ 7 档 AI 难度阶梯；独立 Windows exe 导出、设置面板与 BGM 界面、领域展开横幅；程序化 4 首 BGM、4P ENet 联机压测与平衡模拟。3 张立体舞台（星海神殿 / 浮空仙岛 / 霓虹算力塔）、攀岩跑酷、1v1 / 2v2 / 4 人混战。

---

## 实机截图（Godot 4.4.1 GPU 实时渲染 · 1440×810）

| 3D 极光展台大厅（v0.8） | 星海神殿（多棱星晶簇 + 涡轮风柱） |
|---|---|
| ![选人大厅](docs/screenshots/qa_01_menu.png) | ![星海神殿](docs/screenshots/v08_star_temple_hero.png) |

| 浮空仙岛 · 4P 混战（青碧云海 + 头顶血条） | 霓虹算力塔 · 2v2 组队（赛博天际线 + 散热核心） |
|---|---|
| ![浮空仙岛4P](docs/screenshots/v08_sky_islands_hero.png) | ![霓虹算力塔2v2](docs/screenshots/v08_cyber_tower_hero.png) |

| 攀岩姿态 + 贴面导轨 + 八面体能量晶石 | 局域网 4 槽位大厅预览（红蓝阵营） |
|---|---|
| ![攀岩与能量晶石](docs/screenshots/v08_parkour_action.png) | ![4槽位联机大厅](docs/screenshots/v08_menu_lan_4slot.png) |

| 小鲸鲸 · 「按量计费」铜钱算盘阵 | Claude · 「合规审查」赤金律令天平阵 |
|---|---|
| ![按量计费](docs/screenshots/qa_03_domain_whale.png) | ![合规审查](docs/screenshots/qa_04_domain_claude.png) |

| 白龙娘 · 「算力碾压」八芒星轨阵 | Gemini · 「多模态星穹」双星对称星图阵 |
|---|---|
| ![算力碾压](docs/screenshots/qa_05_domain_chatgpt.png) | ![多模态星穹](docs/screenshots/qa_06_domain_gemini.png) |

| 双领域「阵法对顶」（道具自动压暗不抢戏） | 技能2「巨鲸冲击」（平衡下放版） |
|---|---|
| ![阵法对顶](docs/screenshots/qa_07_domain_clash.png) | ![巨鲸冲击技能2](docs/screenshots/qa_08_combat_skills.png) |

---

## 最近更新（只保留最新三次）

- **v0.9.1**：放射状圆形技能轮盘 HUD（火影 / 异人风格）；7 档 AI 难度阶梯。
- **v0.9-pre**：独立 Win64 exe 导出；设置面板 + BGM 界面；领域展开横幅；全角色战斗 QA 48/48；项目健康检查与战斗指南文档。
- **v0.9-alpha**：程序化 4 首 BGM + 音频闪避；4P ENet 联机压测 8/8 通过；AI 平衡模拟。

## 角色与技能

| 角色 | 技能1 (`小5/右键/K`) | 技能2 (`小7/E/L`) | 技能3 (`小6/U/R`) | 大招·领域 (`小8/中键/F`) |
|---|---|---|---|---|
| **小鲸鲸 · DeepSeek** | 思维水弹三连 | **巨鲸冲击**（平衡下放） | 深海漩涡 | **按量计费**：动/出招实时扣对手血蓝，自身回蓝增伤 |
| **Claude · 克劳德** | 书页裁刃 | **封禁制裁**（1.25s沉默） | 拒绝请求 | **合规审查**：缓对手CD、禁连发同技并周期封技，自身减伤 |
| **ChatGPT · 白龙娘** | 星白龙弹（追踪） | 龙翼突进 | 多模态环 | **算力碾压**：对手信息过载减速并掉血，收束白洞爆裂 |
| **Gemini · 双子星** | 紫星五连射 | **超新星群**（7星齐射） | 四角星雨 | **多模态星穹**：阵眼周期落星精准轰炸，自身加速减CD |

## 操作按键（默认小键盘布局 · 支持全自定义）
大厅【键位设置】与局内右下角【键位设置】均可自由重绑键盘或鼠标键（自动保存至 `user://keybindings.cfg`，采用 `physical_keycode`，关 NumLock 或开中文输入法均生效）。

- **移动与身法**：`WASD` / `方向键` 移动 · `空格` 二段跳 / **蹬墙反跳** · `Shift` / `侧键8` 无敌闪避 · **`Tab / 小键盘9` 切换锁定/自由朝向** · **`G / 小键盘+` 切换目标（多人）** · `Alt+鼠标` 视角 · `ESC` 返回大厅
- **默认小键盘**：`小键盘4` 普攻 · `小键盘5` 技能1 · `小键盘6` 技能3（原U） · `小键盘7` 技能2（原E/L） · `小键盘8` 大招[领域]
- **兼容键位**：`左键 / J` 普攻 · `右键 / K / Q` 技能1 · `E / L` 技能2 · `U / R` 技能3 · `中键 / F / I / O` 大招[领域]

## 局域网联机（同 WiFi / 手机热点）
1. 主机点击【创建房间】（每秒通过 UDP `27891` 广播房间与 IP）。
2. 同学点击【自动扫描到的局域网房间】或填写 IP 点击【直连加入】（ENet UDP `27890`）。
3. 各自选定角色后，房主点击【开始联机对战】即可开打。

## 本地运行与打包
- 双击 `启动游戏.bat` 启动（自动优先运行已导出的独立单文件 `build\AI娘化3D角斗场.exe`，`130.33 MB`；无 `.exe` 时回退自带便携版 Godot 4.4.1）。
- 需要重新导出单文件 Windows `.exe` 时，运行 `tools/fetch_win_templates.py`（HTTP Range 仅拉取 Windows x86_64 导出模板，约 61 MB）后双击 `导出独立EXE.bat`。
- 配套文档与校验工具：[docs/COMBAT_GUIDE.md](docs/COMBAT_GUIDE.md)（全数值与机制手册）、`tools/check_project_health.py`（资源/着色器/署名体检）、`game/scenes/AllCharsCombatQA.tscn`（48 项技能回归）、`game/scenes/Lan4PlayerStressTest.tscn`（4 进程 ENet 压测）、`game/scenes/BalanceSim.tscn`（12 组 AI 平衡模拟）。

## 致谢与许可
- **本项目原创代码与脚本**：[MIT License](LICENSE)。
- **3D 角色模型**（`whale-adult`、`claude-adult`、`chatgpt-adult`、`gemini`）：**Manny / [ningfangtianwai-pixel](https://github.com/ningfangtianwai-pixel)**，[AI Girls 3D](https://github.com/ningfangtianwai-pixel/ai-girls-3d)（[CC BY 4.0](assets/LICENSE_CC_BY_4.0.txt)），完整署名与修改说明见 [ATTRIBUTION.md](ATTRIBUTION.md) 与 [assets/ATTRIBUTION.md](assets/ATTRIBUTION.md)。
- **动作库参考**：[Kinemiq/free-game-animations](https://github.com/Kinemiq/free-game-animations)（CC0 1.0）。
- **引擎与工具**：Godot 4.4.1（MIT）；Blender 4.5.9 LTS（GPL）。
- **品牌声明**：角色名称仅用于同人创作主题识别，不代表各 AI 品牌官方出品或背书。
