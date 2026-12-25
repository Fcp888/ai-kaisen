# 来源、署名与修改说明（ATTRIBUTION）

本项目遵循开源与同人二创规范，所有第三方资产与工具均保留原作者署名与原许可协议。

---

## 1. 3D 角色模型（CC BY 4.0）

> 角色模型：**Manny / [ningfangtianwai-pixel](https://github.com/ningfangtianwai-pixel)**，**AI Girls 3D**，[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。

- **原始仓库**：https://github.com/ningfangtianwai-pixel/ai-girls-3d
- **原始署名文件**：[assets/ATTRIBUTION.md](assets/ATTRIBUTION.md)
- **原始许可文本**：[assets/LICENSE_CC_BY_4.0.txt](assets/LICENSE_CC_BY_4.0.txt)
- **使用的模型**：`whale-adult`（小鲸鲸 · DeepSeek）、`claude-adult`（Claude）、`chatgpt-adult`（ChatGPT · 白龙娘）、`gemini`（Gemini）及对应 `front.png` 预览头像。
- **本项目所做的修改**（按 CC BY 4.0 要求明确标注）：
  - 使用 Blender 4.5.9 LTS 脚本将网格减面至约 4.8 万三角面（保留原始 UV 与贴图）。
  - 统一归一化角色身高至 `1.70m`，居中且脚底贴地。
  - 为静态模型自动建立 19 骨标准人形骨架，并对四位角色重新计算 Laplacian 边平滑权重（保留 `whale-adult` 尾部骨骼）。
  - 烘焙 15 段战斗/待机/移动/施法/受击动作，导出至 `game/assets/models/*.glb`。
- **品牌声明**：角色与品牌名称仅用于识别同人二创主题，不表示各 AI 品牌官方出品或背书。

---

## 2. 人形动作库参考（CC0 1.0）

- **来源**：[Kinemiq / free-game-animations](https://github.com/Kinemiq/free-game-animations)（CC0 1.0 公共领域）。
- **原始动作制作**：Universal Animation Library by Quaternius（quaternius.com），CC0 1.0，由 KinemIQ 重定向整理。
- 本项目在构建与动作设计阶段参考了其骨骼结构与基础动作命名，仓库未直接分发原始压缩包。

---

## 3. 原创道具、音效与字体说明

- **巨型蓝鲸 (`giant_whale.glb`)、Gemini 四角星 (`gemini_star.glb`)**：本项目通过 Blender 4.5.9 LTS 脚本程序化建模与贴图生成（MIT）。
- **3D「封禁」钢印 (`fengjin_stamp.glb`)**：使用 `fontTools` 读取本地 Windows 系统黑体（`simhei.ttf`）两字矢量轮廓后由 Blender 挤出倒角生成；仓库不包含原始字体文件。
- **17 个战斗音效 (`game/assets/audio/*.wav`)**：由 `tools/gen_sfx.py` 使用 Python + `numpy` 离线程序化合成（MIT）。

---

## 4. 使用的开源引擎与工具

- **Godot Engine 4.4.1**：[MIT License](https://godotengine.org/license/)（仓库未打包编辑器可执行文件）
- **Blender 4.5.9 LTS**：[GPL License](https://www.blender.org/about/license/)（仓库未打包 Blender 可执行文件）
