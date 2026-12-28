# 资产来源与署名（game/assets/ 与 game/addons/）

本文件随 `game/` 内分发的第三方资产一并保留，列出已正式合入游戏的素材作者、上游链接与许可。
完整修改说明、第三方 MIT 许可全文与法律文本见项目根目录 [ATTRIBUTION.md](../../ATTRIBUTION.md)。
本项目原创部分采用 [MIT 许可](../../LICENSE)，Copyright (c) 2026 Fcp888。

## 1. 角色模型（CC BY 4.0）

- **作者**：Manny / [ningfangtianwai-pixel](https://github.com/ningfangtianwai-pixel)，**AI Girls 3D**。
- **上游仓库**：https://github.com/ningfangtianwai-pixel/ai-girls-3d
- **许可**：[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。原始署名与许可文本见根目录 `assets/ATTRIBUTION.md`、`assets/LICENSE_CC_BY_4.0.txt`。
- **文件**：`models/whale_adult.glb`、`models/chatgpt_adult.glb`、`models/claude_adult.glb`、`models/gemini.glb` 及对应 `*_BaseColor.png` 贴图，`portraits/` 预览头像。
- **修改**（按 CC BY 4.0 标注）：减面至约 4.8 万三角面（保留原 UV 与贴图）、归一化身高 1.70m 居中贴地、重建 19 骨标准人形骨架与平滑权重、烘焙战斗/待机/移动/施法/受击动作。详见根署名第 1 节。
- **品牌声明**：角色与品牌名称仅用于识别同人二创主题，不表示各 AI 品牌官方出品或背书。

## 2. 运行时人形动作（CC0 1.0）

- **目录**：`animations_cc0/`，8 条 `.glb` 动作 + `mapping.json`（骨骼映射、来源与许可记录）。
- **许可**：[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)。
- **作者与来源**：
  - **Quaternius** · [Universal Animation Library](https://quaternius.com/packs/universalanimationlibrary.html) 与 [UAL 2](https://quaternius.com/packs/universalanimationlibrary2.html)：`Spell_Simple_Enter`、`Spell_Simple_Shoot`、`Sword_Attack`、`Jump_Start`、`Jump_Land`、`ual-ninja-jump-start`。
  - **Kay Lousberg** · [KayKit Character Animations](https://kaylousberg.itch.io/kaykit-character-animations)：`kay-dodge-forward`、`kay-ranged-magic-raise`。
- 由 `Cc0AnimLoader.gd` 在运行时挂载，未改动现用角色 `.glb` 本体。

## 3. GDQuest 着色器与贴图（两种许可）

- **上游**：[GDQuest Godot 4 VFX Assets](https://github.com/gdquest-demos/godot-4-VFX-assets)，目录 `vfx_shaders/`，仅调整存放路径，文件内容未改动。
- `star_shader.gdshader`、`water_shader.gdshader`：[MIT](https://github.com/gdquest-demos/godot-4-VFX-assets/blob/f6034a88877f6ea144ae487694cc8fde82d4da7f/LICENSE)，Copyright (c) 2023-present GDQuest。
- `face_noise_direction.png`、`caustic_texture.png`：[CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)（署名、非商业性使用、相同方式共享）。**商用前需替换这两张贴图**，并检查导出包中是否仍包含原图或其导入产物；分发改编贴图时按相同许可共享并保留 GDQuest 署名、来源与许可链接。

## 4. 战斗与场景特效插件（MIT，位于 game/addons/）

| 目录 | 作者 / 版权人 | 上游仓库 |
|---|---|---|
| `addons/reeboo_vfx/` | REEBOO Labs | https://github.com/reeboolabs/reeboo-stylized-vfx-free |
| `addons/edgeflux_fx/` | gennai（kai777123） | https://github.com/kai777123/godot-4-free-vfx |
| `addons/glyphlux_fx/` | gennai（kai777123） | https://github.com/kai777123/godot-4-free-vfx |
| `addons/atmolux_fx/` | gennai（kai777123） | https://github.com/kai777123/godot-4-free-vfx |
| `addons/emberset/` | jv18creator | https://github.com/jv18creator/emberset-lite |

均为 MIT License，Copyright (c) 2026 各版权人。许可全文见根署名第 8 节；`reeboo_vfx/`、`emberset/` 目录内附原始 LICENSE，三个 `_fx` 目录的许可按上游 [gennai LICENSE](https://github.com/kai777123/godot-4-free-vfx/blob/7549d83bce41f2a209348a17237f2abf76fac766/LICENSE) 记。

## 5. 原创资产（MIT）

- `props/giant_whale.glb`、`props/gemini_star.glb`、`props/fengjin_stamp.glb`：Blender / fontTools 程序化建模与贴图生成。
- `audio/*.wav`：`tools/gen_sfx.py`、`tools/gen_bgm.py` 离线程序化合成。
- 舞台布局与场景搭建：`scripts/arena/StageCatalog.gd`、`scripts/arena/ArenaBuilder.gd`。

## 6. 第三批屏效与结界着色器（MIT，vfx_shaders/batch3/）

下列 9 个着色器已经用户审核选用，正式合入 `vfx_shaders/batch3/`，均为 MIT License，版权全文见根署名第 8 节。

| 文件 | 作者 / 版权人 | 上游 |
|---|---|---|
| `shockwave.gdshader`、`radial_blur.gdshader`、`chromatic.gdshader`、`glitch.gdshader` | kelpekk \| frogy（Juicee） | https://github.com/Kelpekk/Juicee |
| `magic_circle_draw.gdshader` | GonchoMaster Industries（HYPER Magic Circle） | https://godotshaders.com/shader/magic-circle-that-draws-itself-and-opens-into-the-ground/ |
| `energy_shield_ripple.gdshader` | gennai | https://godotshaders.com/shader/energy-shield-with-hit-ripple/ |
| `shockwave_ring.gdshader` | gennai | https://godotshaders.com/shader/shockwave-ring-shader-expanding-ground-blast/ |
| `sword_slash_arc.gdshader` | gennai | https://godotshaders.com/shader/sword-slash-arc/ |
| `lightning_arc.gdshader` | gennai | https://godotshaders.com/shader/lightning-arc-shader-electric-arc-between-two-points/ |

4 个 Juicee 全屏着色器由 `scripts/combat/ScreenFxLayer.gd` 驱动（领域展开 / 对顶 / KO），本项目做了适配修正（冲击波环纵横比、色散改像素单位等），原 MIT 许可保留；各文件头部保留原始来源与版权注释。

## 待审评估（尚未合入）

第三批候选素材（`_asset_eval/batch3/`：Juicee、Kenney、额外动作与着色器等）及 `_asset_eval/` 内其他上游评估副本仍在用户预览筛选阶段，**尚未合入 `game/`**，不在本清单内。其中 9 个着色器已审核合入，见第 6 节；其余正式选用合入后再按各自许可补充署名。