# AI 拟人乱斗 · AI 咒术回战 (`ai-kaisen`)

基于 **Godot 4.4.1** 与 **Blender 4.5.9 LTS** 自动化管线制作的 **原生桌面 3D 格斗小游戏**（100% 离线可玩，支持**局域网 ENet 联机**）。

> 当前为 **v0.4 全角色专属动作与外挂领域动画槽版**：为 4 位角色重做并烘焙各 **22 段专属骨骼动作（共 88 段）**——包含 4 方向闪避、起跳/滞空/落地、角色专属 4 段普攻及 Q/E/R/领域专属起手动作；修复旧版手臂权重被抹平与前倾符号反向问题；预留领域展开**外挂视频/自定义骨骼动作投放槽**（`game/assets/cutins/`）。

---

## 实机截图（Godot 4.4.1 GPU 实时渲染 · 1440×810）

| 3D 极光展台大厅 | 星海神殿 1:30 大圆形角斗场（直径 51m） |
|---|---|
| ![选人大厅](docs/screenshots/qa_01_menu.png) | ![大圆形角斗场](docs/screenshots/qa_02_arena.png) |

| 小鲸鲸 · 「按量计费」铜钱算盘阵 | Claude · 「合规审查」赤金律令天平阵 |
|---|---|
| ![按量计费](docs/screenshots/qa_03_domain_whale.png) | ![合规审查](docs/screenshots/qa_04_domain_claude.png) |

| 白龙娘 · 「算力碾压」八芒星轨阵 | Gemini · 「多模态星穹」双星对称星图阵 |
|---|---|
| ![算力碾压](docs/screenshots/qa_05_domain_chatgpt.png) | ![多模态星穹](docs/screenshots/qa_06_domain_gemini.png) |

| 双领域「阵法对顶」（拉锯条+动态分界幕墙） | 技能2「巨鲸冲击」（平衡下放版） |
|---|---|
| ![阵法对顶](docs/screenshots/qa_07_domain_clash.png) | ![巨鲸冲击技能2](docs/screenshots/qa_08_combat_skills.png) |

---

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

- **移动与身法**：`WASD` / `方向键` 移动 · `空格` 二段跳 · `Shift` / `侧键8` 无敌闪避 · **`Tab / 小键盘9` 切换锁定/自由朝向** · `Alt+鼠标` 视角 · `ESC` 返回大厅
- **默认小键盘**：`小键盘4` 普攻 · `小键盘5` 技能1 · `小键盘6` 技能3（原U） · `小键盘7` 技能2（原E/L） · `小键盘8` 大招[领域]
- **兼容键位**：`左键 / J` 普攻 · `右键 / K / Q` 技能1 · `E / L` 技能2 · `U / R` 技能3 · `中键 / F / I / O` 大招[领域]

## 局域网联机（同 WiFi / 手机热点）
1. 主机点击【创建房间】（每秒通过 UDP `27891` 广播房间与 IP）。
2. 同学点击【自动扫描到的局域网房间】或填写 IP 点击【直连加入】（ENet UDP `27890`）。
3. 各自选定角色后，房主点击【开始联机对战】即可开打。

## 本地运行与打包
- 双击 `启动游戏.bat` 启动（优先独立 `.exe`，否则用自带便携版 Godot 4.4.1 直接原生运行）。
- 如需导出单文件 Windows `.exe`，先在 Godot 编辑器下载 `4.4.1.stable` 导出模板再运行 `导出独立EXE.bat`。

## 致谢与许可
- **本项目原创代码与脚本**：[MIT License](LICENSE)。
- **3D 角色模型**（`whale-adult`、`claude-adult`、`chatgpt-adult`、`gemini`）：**Manny / [ningfangtianwai-pixel](https://github.com/ningfangtianwai-pixel)**，[AI Girls 3D](https://github.com/ningfangtianwai-pixel/ai-girls-3d)（[CC BY 4.0](assets/LICENSE_CC_BY_4.0.txt)），完整署名与修改说明见 [ATTRIBUTION.md](ATTRIBUTION.md) 与 [assets/ATTRIBUTION.md](assets/ATTRIBUTION.md)。
- **动作库参考**：[Kinemiq/free-game-animations](https://github.com/Kinemiq/free-game-animations)（CC0 1.0）。
- **引擎与工具**：Godot 4.4.1（MIT）；Blender 4.5.9 LTS（GPL）。
- **品牌声明**：角色名称仅用于同人创作主题识别，不代表各 AI 品牌官方出品或背书。
