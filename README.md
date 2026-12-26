# AI 拟人乱斗 · AI 咒术回战 (`ai-kaisen`)

基于 **Godot 4.4.1** 与 **Blender 4.5.9 LTS** 自动化管线制作的 **原生桌面 3D 格斗小游戏**（100% 离线可玩，支持**局域网 ENet 联机**）。

> 当前为 **v0.2 全面打磨版**：重做物理惯性动作引擎、升级「星海神殿」1:30 大圆形角斗场、重构双手人体工学键位、强化四大招牌大招与全屏反馈、升级 4 角色专属智能 AI。

---

## 实机截图（Godot 4.4.1 GPU 实时渲染 · 1440×810）

| 3D 极光展台大厅（含局域网扫房） | 星海神殿 1:30 大圆形角斗场（直径 51m） |
|---|---|
| ![选人大厅](docs/screenshots/qa_01_menu.png) | ![大圆形角斗场](docs/screenshots/qa_02_arena.png) |

| DeepSeek 小鲸鲸 · 巨鲸冲击（破浪水幕+尾流环） | Claude · 封禁制裁（3D 钢印+猩红电弧） |
|---|---|
| ![巨鲸冲击](docs/screenshots/qa_03_whale.png) | ![封禁制裁](docs/screenshots/qa_04_fengjin.png) |

| ChatGPT 白龙娘 · 算力碾压（吸积盘+符文领域） | Gemini · 超新星群（四角星芒风暴） |
|---|---|
| ![算力碾压](docs/screenshots/qa_05_domain.png) | ![紫星风暴](docs/screenshots/qa_06_gemini.png) |

| 旋风踢惯性滞空 · 剑弧残影与延迟掉血条 |
|---|
| ![打击感验收](docs/screenshots/qa_07_combat_feel.png) |

---

## v0.2 核心升级
- **物理惯性动作引擎 (`FighterController.gd`)**：二阶欠阻尼弹簧驱动前后俯仰、压弯侧倾、垂直起伏与体积守恒挤压拉伸；跑步急停触发弓背卸力+回正过冲+地面尘环；体术拆分为「蓄势 → 爆发 → 余韵」三相位，支持 `0.18s` 六类输入缓冲、闪避取消与命中确认技能取消。
- **「星海神殿」角斗场 (`ArenaBuilder.gd` & `MainMenu.gd`)**：动态黄昏极光星穹（平滑球面极光 + 闪烁群星 + 星环皓月）、青金石纹黑曜石大理石地面与八芒星金阵、16 根金箍火炬柱、4 座宏伟牌楼、12 面飘动战旗、276 盏 MultiMesh 呼吸观众灯海及高空双层星环；选人大厅同步升级为黑曜石金边极光展台。
- **双手人体工学键位**：彻底解放左手拥挤操作，同时兼容**鼠标流**与**纯键盘流**（`WASD`/`方向键` 移动，右手 `J/K/L/U/I` 或鼠标左/右/中键释放攻击与技能，`Alt+鼠标` 拖拽自由视角）。
- **大招与 UI 反馈 (`Projectile.gd` / `DomainOverlay.gd` / `HUD.gd`)**：巨鲸破浪锥形水幕+脉动尾流环、「封禁」正向不镜像+旋转猩红电弧、领域黑洞扭曲吸积盘+双层地面符文阵+数据光雨、Gemini 四角星十字星芒；HUD 新增延迟残影掉血条、大招金边呼吸脉冲及封禁红边/过载扫描线/大招速度线全屏暗角。
- **4 角色专属智能 AI (`FighterAI.gd`)**：小鲸鲸（深度思考蓄力接大招风筝）、Claude（护盾防反+拒接+抓硬直封禁）、白龙娘（多模态环→龙翼突进→4 连击）、Gemini（高频瞬移绕侧+星雨连射）；支持拟人连段停顿、后撤滑步、预判瞄准及三档难度。

## 角色与技能

| 角色 | 技能1 (`右键/K/Q`) | 技能2 (`E/L`) | 技能3 (`R/U`) | 大招 (`F/I/中键`) |
|---|---|---|---|---|
| **小鲸鲸 · DeepSeek** | 思维水弹三连 | R1 深度思考（×1.65 增伤+回蓝） | 深海漩涡 | **巨鲸冲击**：发射约 2.9× 人物大的发光游动蓝鲸 |
| **Claude · 克劳德** | 书页裁刃 | 宪法护盾（减伤 75%+震开） | 拒绝请求 | **封禁制裁**：发射巨大 3D「封禁」双字，沉默封技 3 秒 |
| **ChatGPT · 白龙娘** | 星白龙弹（追踪） | 龙翼突进 | 多模态环 | **算力碾压**：五条悟「无量空处」式黑洞星空领域 + 白洞坍缩 |
| **Gemini · 双子星** | 紫星五连射 | 星轨瞬移 | 四角星雨 | **超新星群**：倾泻 18 颗蓝紫渐变发光四角星风暴 |

## 操作按键（默认小键盘布局 · 支持全自定义）
大厅【键位设置】与局内右下角【键位设置】均可自由重绑键盘或鼠标键（自动保存至 `user://keybindings.cfg`，冲突自动迁移，支持一键恢复默认）。

- **移动与身法**：`WASD` 或 `方向键` 移动 / `空格` 二段跳 / `Shift` 或 `鼠标侧键8` 无敌闪避残影 / `Tab` 锁定 / `Alt+鼠标` 旋转视角 / `ESC` 返回大厅
- **默认小键盘（推荐，兼容鼠标与 JKLUIO）**：`小键盘4` 普攻（体术4连击） · `小键盘5` 技能1 · `小键盘6` 技能3（原U） · `小键盘7` 技能2（原E/L） · `小键盘8` 大招
- **鼠标流 / 字母键流**：`左键 / J` 普攻 · `右键 / K / Q` 技能1 · `E / L` 技能2 · `U / R` 技能3 · `中键 / F / I / O` 大招

## 局域网联机（同 WiFi / 手机热点）
1. 主机点击【创建房间】（自动显示本机 IP 并每秒通过 UDP `27891` 广播）。
2. 同学打开游戏，点击【自动扫描到的局域网房间】加入，或直接填写主机 IP 点击【直连加入】（ENet UDP `27890`）。
3. 各自选定角色后，房主点击【开始联机对战】即可开打。

## 本地运行方式
- 安装免费开源的 **Godot 4.4.1 标准版**，将 `Godot_v4.4.1-stable_win64.exe` 放入 `tools/godot/` 后双击 `启动游戏.bat`（或直接用 Godot 编辑器打开 `game/project.godot` 按 F5 运行）。
- 如需导出单文件 Windows `.exe`，先在 Godot 编辑器中下载 `4.4.1.stable` 导出模板，再运行 `导出独立EXE.bat`。

## 工程目录
- `game/`：Godot 4.4.1 工程（GDScript、场景、精修角色 `.glb`、三大招牌道具 `.glb`、17 个合成音效 `.wav`、头像）
- `tools/`：Blender 4.5.9 无头自动化脚本（道具建模、轮廓提取、减面绑骨与动作烘焙、立体声音效合成）
- `docs/screenshots/`：7 张 v0.2 实机验收截图
- `assets/ATTRIBUTION.md` & `assets/LICENSE_CC_BY_4.0.txt`：角色开源署名与许可

## 致谢与许可
- **本项目原创代码与脚本**：采用 [MIT License](LICENSE)。
- **3D 角色模型**（`whale-adult`、`claude-adult`、`chatgpt-adult`、`gemini`）：**Manny / [ningfangtianwai-pixel](https://github.com/ningfangtianwai-pixel)**，[AI Girls 3D](https://github.com/ningfangtianwai-pixel/ai-girls-3d)（[CC BY 4.0](assets/LICENSE_CC_BY_4.0.txt)）。本项目进行了减面优化、归一化身高、重绑骨骼与平滑权重及烘焙动作等修改。
- **完整署名与修改说明**：见 [ATTRIBUTION.md](ATTRIBUTION.md) 与上游原文件 [assets/ATTRIBUTION.md](assets/ATTRIBUTION.md)。
- **动作库参考**：[Kinemiq/free-game-animations](https://github.com/Kinemiq/free-game-animations)（源自 Quaternius Universal Animation Library，CC0 1.0）。
- **引擎与工具**：Godot 4.4.1（MIT）；Blender 4.5.9 LTS（GPL）。
- **品牌声明**：角色名称仅用于同人创作主题识别，不代表各 AI 品牌官方出品或背书。
