# AI 娘化 3D 角斗场 · AI Girls 3D Arena (v0.1 初版)

基于 **Godot 4.4.1** 与 **Blender 4.5.9 LTS** 自动化管线制作的 **原生桌面 3D 格斗小游戏**（100% 离线可玩，支持**局域网 ENet 联机**）。

> 当前为 **v0.1 初版**，后续将继续精修骨骼动作、特效表现、数值平衡与跨端导出（独立 EXE / Android APK）。

---

## 实机截图（Godot 4.4.1 GPU 实时渲染）

| 3D 选人大厅（含局域网扫房） | 1:30 大圆形角斗场（直径 51m） |
|---|---|
| ![选人大厅](docs/screenshots/qa_01_menu.png) | ![大圆形角斗场](docs/screenshots/qa_02_arena.png) |

| DeepSeek 小鲸鲸 · 巨鲸冲击（2.9× 蓝鲸） | Claude · 封禁制裁（3D 立体钢印） |
|---|---|
| ![巨鲸冲击](docs/screenshots/qa_03_whale.png) | ![封禁制裁](docs/screenshots/qa_04_fengjin.png) |

| ChatGPT 白龙娘 · 算力碾压（领域展开） | Gemini · 超新星群（紫星风暴） |
|---|---|
| ![算力碾压](docs/screenshots/qa_05_domain.png) | ![紫星风暴](docs/screenshots/qa_06_gemini.png) |

---

## 角色与技能

| 角色 | Q | E | R | F（招牌大招） |
|---|---|---|---|---|
| **小鲸鲸 · DeepSeek** | 思维水弹三连 | R1 深度思考（×1.65 增伤+回蓝） | 深海漩涡 | **巨鲸冲击**：发射约 2.9× 人物大的发光游动蓝鲸 |
| **Claude · 克劳德** | 书页裁刃 | 宪法护盾（减伤 75%+震开） | 拒绝请求 | **封禁制裁**：发射巨大 3D「封禁」双字，沉默封技 3 秒 |
| **ChatGPT · 白龙娘** | 星白龙弹（追踪） | 龙翼突进 | 多模态环 | **算力碾压**：五条悟「无量空处」式黑洞星空领域 + 白洞坍缩 |
| **Gemini · 双子星** | 紫星五连射 | 星轨瞬移 | 四角星雨 | **超新星群**：倾泻 18 颗蓝紫渐变发光四角星风暴 |

## 操作按键
- `WASD` 移动 / `空格` 二段跳 / `Shift` 无敌闪避残影
- `鼠标左键` 或 `J`：体术 4 连击（左直拳 → 右重直 → 摆勾拳 → 360° 凌空旋风踢）
- `Q / E / R / F`：角色技能与大招
- `Tab`：切换软锁定 / `鼠标右键拖拽`：自由视角 / `ESC`：返回大厅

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
- `docs/screenshots/`：6 张实机验收截图
- `assets/ATTRIBUTION.md` & `assets/LICENSE_CC_BY_4.0.txt`：角色开源署名与许可

## 致谢与许可
- **本项目原创代码与脚本**：采用 [MIT License](LICENSE)。
- **3D 角色模型**（`whale-adult`、`claude-adult`、`chatgpt-adult`、`gemini`）：**Manny / [ningfangtianwai-pixel](https://github.com/ningfangtianwai-pixel)**，[AI Girls 3D](https://github.com/ningfangtianwai-pixel/ai-girls-3d)（[CC BY 4.0](assets/LICENSE_CC_BY_4.0.txt)）。本项目进行了减面优化、归一化身高、重绑骨骼与平滑权重及烘焙动作等修改。
- **完整署名与修改说明**：见 [ATTRIBUTION.md](ATTRIBUTION.md) 与上游原文件 [assets/ATTRIBUTION.md](assets/ATTRIBUTION.md)。
- **动作库参考**：[Kinemiq/free-game-animations](https://github.com/Kinemiq/free-game-animations)（源自 Quaternius Universal Animation Library，CC0 1.0）。
- **引擎与工具**：Godot 4.4.1（MIT）；Blender 4.5.9 LTS（GPL）。
- **品牌声明**：角色名称仅用于同人创作主题识别，不代表各 AI 品牌官方出品或背书。
