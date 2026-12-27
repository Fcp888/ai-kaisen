# AI 拟人乱斗 · AI 咒术回战 (`ai-kaisen`)

基于 **Godot 4.4.1** 与 **Blender 4.5.9 LTS** 自动化管线制作的 **原生桌面 3D 格斗小游戏**（100% 离线可玩，支持**局域网 ENet 联机**）。

> **v0.11.4** · 支持离线对战和最多 4 人局域网联机（支持粘贴邀请口令自动提 IP 与记忆上次直连），可选 1v1、2v2 或 4 人混战；内置斜切三层延迟残影血条、连段累计伤害动态副栏、3D 扇形错位分级伤害飘字、《咒术回战》式「封闭结界 / 开放领域」、「标准 1× / 超大 4.5×」场地、圆形战术雷达、多人阵亡观战切镜，以及**手机横屏多指虚拟摇杆与差异化触觉震动适配**。

- **5 张立体对战舞台**各有不同的高台、风柱与掩体，分别为星海神殿 / 浮空仙岛 / 霓虹算力塔 / 玄冰剑阁 / 青竹林谷。
- **6 首专属 BGM** 均可无缝循环，大厅和每张舞台各有一首。
- **7 档 AI** 可选新手、标准、困难、炼狱、宗师、魔王和镜影自学习。魔王有属性加成，镜影根据以往对局习惯调整打法。

---

## 实机截图（Godot 4.4.1 GPU 实时渲染 · 1440×810）

| 斜切三层延迟残影血条 + 手机多指触控模式（PC 可测） | 超大场 4.5× 俯瞰（开放领域仅占 ~1/4 + 战术雷达） |
|---|---|
| ![新血条与手机触控](docs/screenshots/v0112_mobile_touch_hud.png) | ![超大场开放领域](docs/screenshots/v0110_giant_arena_domain.png) |

| 封闭式结界（17.5m · 困敌穹顶） | 星海神殿（多棱星晶簇 + 涡轮风柱） |
|---|---|
| ![封闭结界](docs/screenshots/v0110_closed_barrier.png) | ![星海神殿](docs/screenshots/v08_star_temple_hero.png) |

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

- **v0.11.4** 升级高可读 **3D 浮动伤害数字**（普通/重击/高爆发三档配色与弹射缩放 + 扇形错位防连段重叠，并发上限 18）；强化受击方向火花、重型弹道对撞火花与**手机端轻/重/闪避/领域差异化触觉震动**；局域网联机新增一键**「粘贴识别」邀请口令自动提取 IP** 与记忆上次直连 IP；HUD 新增**连段累计伤害动态副栏**，4P/2v2 侧边小血条统一延迟白条残影与 `[KO]` 灰化标记。
- **v0.11.3** 可破坏晶柱新增**受击 3D 微型血条与残血裂纹增亮脉冲**；2v2 / 4P 本地玩家倒地后自动切换**平滑观战视角**（按 `G/Tab/切` 自由切人）与顶部轻量观战胶囊，开局入场丝滑黑金淡入；手机触控新增**透明度 3 档（100%/80%/58%）**与**固定 / 随手浮动摇杆**持久化自定义，键位面板同步补齐触控模式提示；多人头顶名牌升级延迟白条残影与沉默/过载徽标。
- **v0.11.2** **血条重磅升级**（双侧斜切金属质感血槽、10% 斩杀刻度、受击白闪 + `0.28s` 延迟残影追赶、精确血量数字、`<28%` 濒死红脉动 + 反杀领域微标、护盾亮框与斜切蓝/大招流光条）+ **手机端全面适配**（多指独立虚拟摇杆 + 扇形技能直触热区 + 闪/跳/锁/切副按钮 + 右半屏滑视角、刘海/手势条 SafeArea 自动避让、设置新增「手机触控按键」三档开关、移动端 `Mobile` Vulkan 渲染器与 Android `arm64-v8a` 导出预设，详见 [docs/ANDROID_BUILD.md](docs/ANDROID_BUILD.md)）；新增 `MobileAndHudQA` 20 项回归。

## 角色与技能

| 角色 | 技能1 (`小5/右键/K`) | 技能2 (`小7/E/L`) | 技能3 (`小6/U/R`) | 大招·领域 (`小8/中键/F`) |
|---|---|---|---|---|
| **小鲸鲸 · DeepSeek** | 思维水弹三连 | **巨鲸冲击**（平衡下放） | 深海漩涡 | **按量计费**：动/出招实时扣对手血蓝，自身回蓝增伤 |
| **Claude · 克劳德** | 书页裁刃 | **封禁制裁**（1.25s沉默） | 拒绝请求 | **合规审查**：缓对手CD、禁连发同技并周期封技，自身减伤 |
| **ChatGPT · 白龙娘** | 星白龙弹（追踪） | 龙翼突进 | 多模态环 | **算力碾压**：对手信息过载减速并掉血，收束白洞爆裂 |
| **Gemini · 双子星** | 紫星五连射 | **超新星群**（7星齐射） | 四角星雨 | **多模态星穹**：阵眼周期落星精准轰炸，自身加速减CD |

**BalanceSim 实测（v0.10.1 R4）** · 星海神殿，标准 AI，60 场（每角色出战 30 场，单场限时 45 秒）。胜率：**claude 56.7% / gemini 50.0% / whale 50.0% / chatgpt 43.3%**（极差仅 `13.4` 个百分点，总伤害 `26,492–28,870`）。

## 操作按键

在【键位设置】切换预设，保留已有鼠标绑定。上方技能表列出初始兼容键。

| 预设 | 普攻 | 技能 1 | 技能 2 | 技能 3 | 领域 | 切换锁定 |
|---|---|---|---|---|---|---|
| 小键盘（默认） | 小4 | 小5 | 小7 | 小6 | 小8 | 小9 |
| 笔记本/全键 | J | Q | E | R | F | Tab |

- 用 `WASD` 或方向键移动，`空格` 跳跃、二段跳或蹬墙，`Shift` 闪避，`G` 切换目标，解除锁定后用 `Alt + 鼠标` 调整视角。
- 局内按 `Esc` 打开设置（单机暂停，联机继续），按 `F1` 查看或收起技能卡。

## 局域网联机（最多 4 人）

1. 所有人连接同一 WiFi 或手机热点。房主点击【创建房间】，选择舞台和赛制。
2. 其他人进入联机页，点击自动发现的房间即可加入，无需输入 IP。找不到时点【刷新房间】（UDP `27891`），或展开【手动直连加入】输入房主局域网 IP（UDP `27890`）。
3. 各自选好角色，由房主点击【开始联机对战】。

## 本地运行与打包
- 双击 `启动游戏.bat` 启动（自动优先运行已导出的独立单文件 `build\AI娘化3D角斗场.exe`，`130.78 MB`；无 `.exe` 时回退自带便携版 Godot 4.4.1）。
- 需要重新导出单文件 Windows `.exe` 时，运行 `tools/fetch_win_templates.py`（HTTP Range 仅拉取 Windows x86_64 导出模板，约 61 MB）后双击 `导出独立EXE.bat`。
- 配套文档与校验工具：[docs/COMBAT_GUIDE.md](docs/COMBAT_GUIDE.md)（全数值与机制手册）、`tools/check_project_health.py`（资源/着色器/署名体检）、`game/scenes/AllCharsCombatQA.tscn`（48 项技能回归）、`game/scenes/Lan4PlayerStressTest.tscn`（4 进程 ENet 压测）、`game/scenes/BalanceSim.tscn`（传入 `--rounds=3` 模拟 36 场）。

## 致谢与许可
- **本项目原创代码与脚本**：[MIT License](LICENSE)。
- **3D 角色模型**（`whale-adult`、`claude-adult`、`chatgpt-adult`、`gemini`）：**Manny / [ningfangtianwai-pixel](https://github.com/ningfangtianwai-pixel)**，[AI Girls 3D](https://github.com/ningfangtianwai-pixel/ai-girls-3d)（[CC BY 4.0](assets/LICENSE_CC_BY_4.0.txt)），完整署名与修改说明见 [ATTRIBUTION.md](ATTRIBUTION.md) 与 [assets/ATTRIBUTION.md](assets/ATTRIBUTION.md)。
- **动作库参考**：[Kinemiq/free-game-animations](https://github.com/Kinemiq/free-game-animations)（CC0 1.0）。
- **引擎与工具**：Godot 4.4.1（MIT）；Blender 4.5.9 LTS（GPL）。
- **品牌声明**：角色名称仅用于同人创作主题识别，不代表各 AI 品牌官方出品或背书。
