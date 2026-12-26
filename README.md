# AI 拟人乱斗 · AI 咒术回战 (`ai-kaisen`)

基于 **Godot 4.4.1** 与 **Blender 4.5.9 LTS** 自动化管线制作的 **原生桌面 3D 格斗小游戏**（100% 离线可玩，支持**局域网 ENet 联机**）。

> 当前为 **v0.8 独立美术主题舞台 + 高精交互物件 + 智能防遮挡镜头 + 4 槽位局域网大厅版**：3 张舞台各自拥有独立天空/地板着色器与地标建筑（星海神殿黄昏星环 / 浮空仙岛青碧云海青玉台 / 霓虹算力塔赛博天际线电路天台），全面重做多棱星晶簇、带警示环/防撞肋/顶灯的散热核心、细环螺旋风柱、八面体能量晶石与贴面攀岩导轨（领域展开自动压暗不抢戏）；新增射线防遮挡相机、2v2/4P 头顶精简阵营血条、4 槽位联机大厅预览及 AI 光球拾取与散热核心引爆战术。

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

## v0.8 深度打磨亮点
- **三套独立天空/地板着色器与建筑体系（`ArenaBuilder.gd`）**：
  - `star_temple`（星海神殿）：暖金极光星环月 + 曜石金纹大理石罗盘 + 石质挑檐。
  - `sky_islands`（浮空仙岛）：青碧仙侠天穹与层叠云海 + 青玉雕纹石台与灵脉裂隙 + 浮空倒锥岩底 + 玉桥低护栏。
  - `cyber_tower`（霓虹算力塔）：靛紫赛博夜空与 26 座霓虹天际线高楼 + 拉丝钛合金 PCB 电路天台 + 钢构立柱/桁架 + 警示斜纹带。
  - 全部高台镶边、攀岩导轨、桥栏、远景霓虹窗带、风柱与可破坏掩体均联动 `set_domain_blend()` 领域压暗，确保国漫修仙大阵线条锐利零 glare。
- **高精多部件交互物件（`StageProps.gd`）**：
  - 多棱星晶簇（八棱石座 + 主晶尖 + 3 侧晶刺 + 低眩光内芯）、散热核心（八棱重座 + 黄黑警示环 + 4 钢肋 + 3 散热鳍 + 脉冲红灯）、涡轮风柱（凹槽叶轮 + 细环 + 螺旋风带 + 上升灵尘）、八面体能量晶石（双细轨光环）、贴面攀岩导轨（`0.008m` 紧贴立面）。
- **防遮挡相机与多人可读性 HUD（`ArenaMain.gd` / `HUD.gd`）**：
  - `PhysicsRayQueryParameters3D` 排除角色检测地形遮挡（`0.45m` 余量，快进缓回），动态跟随场地半径并在 `2v2/4P` 高差战斗时自动拉升视角。
  - `2v2/4P` 新增 `74×16` 屏幕投影头顶血条（`友·白龙娘` / `敌·Claude` / `P4·Gemini`），顶部徽章实时显示场地与赛制（如 `霓虹算力塔 · 2v2`），底部键位提示精简至 `11px` 双行。
- **4 槽位局域网大厅与 AI 战术（`MainMenu.gd` / `FighterAI.gd`）**：
  - `LAN` 页实时展示 P1~P4 蓝/红阵营槽位、归属（本机/玩家ID/AI 补位）与角色高亮条；`2v2/4P` 支持房主单人开房并自动补 AI。
  - `ROSTER` 页新增当前场地一句话说明。
  - `FighterAI.gd` 支持按难度距离阈值拾取掉落光球（简单不抢球，无逐帧抖动）以及敌贴近散热核心时安全距外用 `Q` 引爆。
- **新增真实 GPU 6 场景验收脚本**：`game/scenes/StageVisualQA.tscn`。

## v0.7 多场地立体战斗 & 多人模式
- **3 张可交互立体舞台（`StageCatalog.gd` / `StageProps.gd` / `ArenaBuilder.gd`）**：
  - **星海神殿（`star_temple`）**：保留 1:30 经典中心决斗场，外圈新增 4 座可攀爬大理石看台、4 座可破坏星晶掩体柱（打碎掉落回蓝/回血/回能球）与 2 座星轨弹跳阵。
  - **浮空仙岛（`sky_islands`）**：多层悬空玉石岛屿（高 `3.2m~6.0m`）、跨岛斜坡栈桥、发光符文攀岩墙、4 座上升灵气风柱（`UpdraftPad`）与 4 座可破坏灵柱。
  - **霓虹算力塔（`cyber_tower`）**：双层机房天台（`2.6m~5.0m`）、可攀爬散热墙、4 座**爆炸散热核心**（击碎触发范围过载减速与击飞）与 3 座重力跃迁台。
- **攀岩 / 抓边翻越 / 蹬墙反跳（`ParkourController.gd`）**：靠近带发光导轨的立面按方向推进即可攀爬（体力自动恢复），到达平台顶边缘自动触发 `Ledge_Mantle` 翻越，攀墙按空格触发 `Wall_Jump` 蹬墙反跳；配合 `tools/anim_clips.py` 新增 3 段跑酷动作（**4 角色 × 25 段 = 100 段骨骼动作**）与 5 个新音效（`climb_step` / `mantle` / `jump_pad` / `pillar_break` / `pickup_orb`）。
- **多人战斗：`1v1 / 2v2 组队 / 4人混战`（`GameState.gd` / `NetworkManager.gd` / `ArenaMain.gd` / `HUD.gd` / `FighterAI.gd`）**：
  - `2v2` 组队启用友伤免疫（普攻/技能/领域均不伤队友），按队伍判定胜负；`4人混战` 支持动态多目标锁定切换（**`G / 小键盘+`** 切换下一存活敌人，目标倒地自动重锁）。
  - `HUD.gd` 在 `>2` 人时于右上角显示精简 `P3 / P4` 血条与队伍标签；攀岩消耗体力时在底部动态显示体力细条。
  - `NetworkManager.gd` 扩展至最多 **4 人联机房间**（未满槽位自动补 AI），UDP 广播与大厅页面同步场地与赛制。
  - `FighterAI.gd` 支持多目标索敌、2v2 敌我识别与高台风柱追击。

## v0.5 精品多屏大厅 UI
- **分屏导航架构（`MainMenu.gd`）**：极简主页（左留白导航轨 + 极光星空 + 速战胶囊）→ 独立【单人/训练场 · 选人与技能难度页】（真实立绘卡片、技能栏点击联动右侧动作演示、分段难度/场地/赛制选择）→ 独立【局域网联机页】（角色快切、一键复制 IP、建房/自动发现/直连/场地赛制同步）。
- **右侧 3D 动作轮播展示台**：每 `3.8s` 自动轮播角色专属技能/连段/领域动作，支持【切换动作】按钮与右侧鼠标拖拽 `360°` 旋转；底座光环与星尘随角色主色联动。

## v0.4 动作与绑定大升级
- **4 角色 × 22 段专属骨骼动作（共 88 段 · `tools/anim_clips.py`）**：保留并扩展 `Idle`（性格待机）、`Run`、`Jump_Rise`、`Jump_Air`、`Jump_Land`、`Dodge` / `Dodge_Back` / `Dodge_Left` / `Dodge_Right`（按方向键相对角色朝向切换）、`Hit_Light`、`Hit_Heavy`、`KO_Death`、`Victory`（性格胜利动作）、`Melee_1..4`（每人专属 4 段体术：小鲸鲸水掌→双推掌→甩尾勾拳→回旋鞭腿；Claude 挥袖→直刺→上挑→鞭腿；白龙娘刺拳→重龙拳→升龙拳→飞踢；Gemini 刺拳→垫踢→双星交叉斩→360°旋风踢），以及 16 套独立技能动作（`Skill_Q` / `Skill_E` / `Skill_R` / `Domain_Pose`）。
- **根治手臂发僵与动作反向问题（`tools/rig_and_animate.py`）**：
  - 修正旧版 `rig_and_animate.py` 躯干前倾符号相反的问题（Blender 世界 `+X` 右手定则：上行骨骼 `+rx` 才是前倾，下行四肢 `-rx` 才是前挥）。
  - 修复 `whale-adult.glb` 原有 25 组手绘权重被清空的 Bug；针对 `claude / chatgpt / gemini` 自动对齐真实手臂 Y 轴质心并加入 `relax_seam_jumps()` 接缝权重过渡平滑，解决粘连袖口/裙摆拉丝并恢复手臂/尾巴/裙摆动态。
- **领域外挂动画投放槽（`DomainCutin.gd` + `game/assets/cutins/README.txt`）**：后续拿到外部动画后，只需放入 `res://assets/cutins/<char_id>_domain.ogv`（或 `user://cutins/`）即可自动播放可跳过过场视频；也可在角色 GLB 中放入名为 `Domain_Custom` 的剪辑自动替代内置 `Domain_Pose`。未投放时不报错、不阻塞。

## v0.3.1 朝向与锁敌重做
- **修复角色 180° 反向朝向（`FighterController.gd`）**：Blender 导出的 glTF 模型正前方为 Godot `+Z`，在 `model_root` 内对实例化节点应用 `inst.rotation.y = PI`，使 4 位角色正脸、四肢、尾巴与 15 段烘焙动作统一对齐 Godot `-Z` 前方（大厅展台仍正对镜头）。
- **开关式锁敌 / 自由朝向（`Tab / 小键盘9` · `FighterController.gd` / `ArenaMain.gd` / `HUD.gd`）**：参考《异人之下》手游战斗逻辑，取消“持续后拉自动解锁”，改为显式切换并在右下角徽章实时提示：
  - **锁定模式（`已锁定对手`）**：角色始终面向对手（后撤也不转身），对手身上浮现低光污染金色 3D 菱形准星（内外双环反向旋转），镜头为过肩对决视角，普攻/技能自动朝对手施放。
  - **自由朝向（`自由朝向`）**：完全按移动方向转身（按左朝左、按右朝右、按后朝镜头，松手保持当前朝向），普攻与技能沿移动/面朝方向释放且不自动吸附对手，准星隐藏，切换瞬间无缝锁定当前镜头偏航角（贴墙沿视线轴收距、不甩视角）。
- **修复 `Tab` 键码（`KeybindManager.gd` / `project.godot`）**：修正 `lock_toggle` 的 `Tab` `physical_keycode` 为 Godot 4 标准值 `4194306`（`KEY_TAB`），修复旧值 `9` 导致 `Tab` 键无法触发且 HUD 显示空白的问题。

## v0.3 核心升级
- **全员国漫修仙大阵（`DomainOverlay.gd`）**：借鉴《凡人修仙传》多层差速反旋阵盘、《吞噬星空》由阵眼向外逐层刻画线条、`《剑来》/《黑神话：悟空》/《燕云十六声》`墨底金青红紫锐利对比及《永劫无间》/《罪恶装备 Strive》低 Bloom 可读性原则。所有线条采用抗锯齿 SDF 硬边绘制，`ALBEDO <= 0.96`，搭配 12 根 `MultiMesh` 垂直阵柱与 12 道经纬穹顶弧，**彻底消除糊光彩带与白屏过曝**。
- **双领域「阵法对顶」拉锯机制（`ArenaMain.gd` & `HUD.gd`）**：一方已开领域时另一方再开 `F` 触发 `5.0s` 对顶，两套大阵沿动态锯齿金白分界线分割场地，交锋造成伤害实时推移分界线与顶部拉锯条，压制胜出方吞噬全场并触发 `145` 爆裂收束，势均力敌则双阵崩解抵消。
- **全员平衡调整**：小鲸鲸「巨鲸冲击」（`125` 伤）、Claude「封禁制裁」（`118` 伤 / `1.25s` 沉默）、Gemini「超新星群」（`7` 颗齐射总伤约 `140`）全部下放至技能2（`E / L / 小键盘7`）；白龙娘「算力碾压」保留为领域并重做为清晰八芒星轨阵。
- **AI 对顶策略（`FighterAI.gd`）**：适配新 `E` 槽主力投射，新增三档概率主动开领域对顶（`25% / 72% / 95%`）及敌阵专属应对（按量计费内减少乱跑、合规审查内主动错开 `Q/E/R`）。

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
