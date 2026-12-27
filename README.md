# AI 拟人乱斗 · AI 咒术回战 (`ai-kaisen`)

基于 **Godot 4.4.1** 与 **Blender 4.5.9 LTS** 自动化管线制作的 **原生桌面 3D 格斗小游戏**（100% 离线可玩，支持**局域网 ENet 联机**）。

> **v0.11.7** · 支持离线对战和最多 4 人局域网联机（支持粘贴邀请口令自动提 IP 与记忆上次直连），可选 1v1、2v2 或 4 人混战；内置斜切三层延迟残影血条、连段累计伤害、受击方位屏边红弧警示、战后 `S+/S/A/B` 评级与战绩徽标、《咒术回战》式「封闭结界 / 开放领域」20:9 国漫篆印特写、「标准 1× / 超大 4.5×」带 12 座外圈界碑场地、圆形战术雷达，以及**全弹窗 SafeArea + 去 PC 键帽穿帮的原生级手机横屏触控适配**。

- **5 张立体对战舞台**各有不同的高台、风柱与掩体，分别为星海神殿 / 浮空仙岛 / 霓虹算力塔 / 玄冰剑阁 / 青竹林谷。
- **6 首专属 BGM** 均可无缝循环，大厅和每张舞台各有一首。
- **7 档 AI** 可选新手、标准、困难、炼狱、宗师、魔王和镜影自学习。魔王有属性加成，镜影根据以往对局习惯调整打法。

---

## 实机截图（Godot 4.4.1 GPU 实时渲染 · 1440×810）

| 斜切三层延迟残影血条 + 手机原生触控模式（无 PC 键帽） | 国漫暗金篆印领域切入（20:9 全面屏 + 封闭/开放副标） |
|---|---|
| ![新血条与手机触控](docs/screenshots/v0112_mobile_touch_hud.png) | ![国漫篆印领域切入](docs/screenshots/v0117_domain_cutin_seal.png) |

| 封闭式结界（17.5m · 困敌穹顶） | 超大场 4.5× 俯瞰（12 座外圈界碑 + 开放领域仅占 ~1/4） |
|---|---|
| ![封闭结界](docs/screenshots/v0110_closed_barrier.png) | ![超大场开放领域](docs/screenshots/v0110_giant_arena_domain.png) |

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

- **v0.11.7** 新增**受击来袭方向屏边红弧指示器**（4P 混战 / 超大场被背后或侧翼攻击瞬间在屏幕对应方向闪烁锐利暗红/炽金弧形箭头，防背刺找人）；`SettingsPanel` 与 `KeybindPanel` 全面补齐手机横屏 SafeArea 自动内缩、自适应尺寸与大触控热区；`StageVisualQA` 扩充至第 18 帧实拍国漫双环篆印领域切入图；完成 5 组跨舞台与超大开放场 `BalanceSim` 平衡实测。
- **v0.11.6** `DomainCutin` 适配 **20:9 手机全面屏与安全区**并新增**国漫暗金双环篆印装饰**；超大场新增 **12 座外圈方位界碑灯柱**与 `17.5m / 25.5m` 地面低存在感领域尺度参考刻线；`AudioManager` 新增 4P 混战 `35ms` 同类短音效防破音限流与 `play_hit_combo` 连段音高递增激励；历史战绩弹窗与分享摘要同步记录展示 **`S+/S/A/B` 评级徽标**与**双领域/超大场规则标签**。
- **v0.11.5** **真手游模式零 PC 键帽穿帮**（触控开启自动把 `[Esc]/[F1]/小4/小5/小7/小8` 切换为 `设置/技能/连击/蓝耗/100能` 等原生手游微标并隐藏重复锁敌条）；结算弹窗新增 **`S+/S/A/B` 落章段位评级**；训练场面板加一键折叠；[FighterAI.gd](game/scripts/ai/FighterAI.gd) 学会在对手开**开放领域**时沿最短路线闪避出圈、开**封闭结界**时不撞墙改反打或对顶，[BalanceSim.gd](game/scripts/qa/BalanceSim.gd) 新增跨地图/超大场/双领域参数实测；大厅 3D 展台换角新增主题色光圈涟漪，`MobileAndHudQA` 扩充至 `32/32` 全覆盖。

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
