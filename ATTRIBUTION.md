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
- **大厅与 5 张舞台的 6 首循环音乐**（`game/assets/audio/bgm_*.wav`）由本项目的 `tools/gen_bgm.py` 生成。舞台布局与场景搭建见 `StageCatalog.gd` 和 `ArenaBuilder.gd`。项目原创部分的 [MIT 许可](LICENSE) 署名为 `Copyright (c) 2026 Fcp888`，新增的第三方场景特效另见第 5 节。

---

## 4. 使用的开源引擎与工具

- **Godot Engine 4.4.1**：[MIT License](https://godotengine.org/license/)（仓库未打包编辑器可执行文件）
- **Blender 4.5.9 LTS**：[GPL License](https://www.blender.org/about/license/)（仓库未打包 Blender 可执行文件）

---

## 5. 3D 战斗与场景特效（5 组 MIT 插件）

本项目通过 `game/scripts/combat/VfxLibrary.gd` 调用下列预设。三个以 `_fx` 结尾的目录来自同一仓库，版权人按上游许可文件记为 **gennai**。

| 插件与上游仓库 | 作者 / 版权人 | 项目目录 | 用途 |
|---|---|---|---|
| [REEBOO Stylized VFX Free](https://github.com/reeboolabs/reeboo-stylized-vfx-free) | REEBOO Labs | `game/addons/reeboo_vfx/` | 斩击、金色命中火花、拾取闪烁 |
| [Godot 4 Free VFX · EDGEFLUX](https://github.com/kai777123/godot-4-free-vfx) | gennai（kai777123） | `game/addons/edgeflux_fx/` | 弧形斩击、钢色火花 |
| [Godot 4 Free VFX · GLYPHLUX](https://github.com/kai777123/godot-4-free-vfx) | gennai（kai777123） | `game/addons/glyphlux_fx/` | 暗紫能量爆裂 |
| [Godot 4 Free VFX · ATMOLUX](https://github.com/kai777123/godot-4-free-vfx) | gennai（kai777123） | `game/addons/atmolux_fx/` | 青竹林谷、星海神殿的萤火 |
| [Emberset Lite](https://github.com/jv18creator/emberset-lite) | jv18creator | `game/addons/emberset/` | 闪电冲击波、螺旋漩涡门、晶石光柱 |

上游许可原文见 [REEBOO Labs](https://github.com/reeboolabs/reeboo-stylized-vfx-free/blob/fddedf658887add1aa62c8bc532f08b43b23528a/LICENSE)、[gennai](https://github.com/kai777123/godot-4-free-vfx/blob/7549d83bce41f2a209348a17237f2abf76fac766/LICENSE) 和 [jv18creator](https://github.com/jv18creator/emberset-lite/blob/a6c102166f5080795884adc8fb7e44bfb800bd8d/LICENSE)。版权声明与 MIT 全文收录在第 8 节。

## 6. GDQuest 着色器与贴图（两种许可）

**GDQuest** 的 [Godot 4 VFX Assets](https://github.com/gdquest-demos/godot-4-VFX-assets) 对代码与美术素材采用[不同许可](https://github.com/gdquest-demos/godot-4-VFX-assets/blob/f6034a88877f6ea144ae487694cc8fde82d4da7f/LICENSE)。下列 4 个文件从上游复制至 `game/assets/vfx_shaders/`，仅调整存放路径，文件内容未改动。

| 上游材质 | 代码 / Shader（MIT） | 配套贴图（CC BY-NC-SA 4.0） |
|---|---|---|
| [Iridescent · 虹彩星体](https://github.com/gdquest-demos/godot-4-VFX-assets/tree/f6034a88877f6ea144ae487694cc8fde82d4da7f/materials/iridescent/source) | `star_shader.gdshader` | `face_noise_direction.png` |
| [3D Stylized Water · 风格化水面](https://github.com/gdquest-demos/godot-4-VFX-assets/tree/f6034a88877f6ea144ae487694cc8fde82d4da7f/materials/3d_stylized_water/source) | `water_shader.gdshader` | `caustic_texture.png` |

**商用前需替换这两张 PNG**，并检查导出包中是否仍包含原图或其导入产物。两张贴图遵循 [CC BY-NC-SA 4.0（署名、非商业性使用、相同方式共享）](https://creativecommons.org/licenses/by-nc-sa/4.0/)。分享时须保留 GDQuest 署名、来源和许可链接，标明修改情况，分发改编贴图时按相同许可共享。许可及免责条款见[法律文本](https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode)。两个 Shader 的 MIT 条款见第 8 节。

## 7. 运行时与预览用人形动作

**v0.15.1 运行时动作**　`game/assets/animations_cc0/` 内 8 条动作均采用 [CC0-1.0](https://creativecommons.org/publicdomain/zero/1.0/)。骨骼映射与来源记录见同目录的 `mapping.json`。`Cc0AnimLoader.gd` 在运行时挂载动作，未改动现用 4 个角色 `.glb` 文件。

| 原作者与动作库 | 直接用于战斗（5 条） | 已挂载备用（3 条） |
|---|---|---|
| Quaternius · [Universal Animation Library（UAL）](https://quaternius.com/packs/universalanimationlibrary.html) 与 [UAL 2](https://quaternius.com/packs/universalanimationlibrary2.html) | `Spell_Simple_Enter`（Q/5）、`ual-ninja-jump-start`（起跳）、`Jump_Land`（落地） | `Spell_Simple_Shoot`、`Sword_Attack`、`Jump_Start` |
| Kay Lousberg · [KayKit Character Animations](https://kaylousberg.itch.io/kaykit-character-animations) | `kay-ranged-magic-raise`（F 开领域）、`kay-dodge-forward`（前闪避） | — |

**预览素材**　待审预览器列出 20 个动作，其中 17 个采用 CC0 1.0，3 个采用 CC BY 4.0。另一个演示项目还预览了 Quaternius 免费版中的 `Spell_Simple_Enter`。实际挂载范围见上表，第 2 节的 KinemIQ 动作参考单独列出。

| 原作者与动作库 | 预览动作 | 整理来源 | 许可 |
|---|---|---|---|
| Quaternius · [Universal Animation Library 免费版](https://quaternius.itch.io/universal-animation-library) | `Punch_Jab`、`Punch_Cross`、`Punch_Enter`、`Sword_Attack`、`Spell_Simple_Shoot`、`Roll`、`Hit_Chest`、`Hit_Head`、`Death01`、`Sprint_Loop`、`Jump_Start`、`Jump_Land` | [J-Ponzo 的 glTF 整理版](https://github.com/J-Ponzo/gltf-universal-animation-library) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| Quaternius · [Universal Animation Library 2](https://quaternius.com/packs/universalanimationlibrary2.html) | `ual-melee-hook`、`ual-climb-up-1m-rm`、`ual-ninja-jump-start` | [RavioleLabs / Game Motion Library](https://github.com/RavioleLabs/game-motion-library) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| Kay Lousberg · [KayKit Character Animations](https://kaylousberg.itch.io/kaykit-character-animations) | `kay-dodge-forward`、`kay-ranged-magic-raise` | [RavioleLabs / Game Motion Library](https://github.com/RavioleLabs/game-motion-library) | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |

[RavioleLabs 的 Strike 与 Dance](https://github.com/RavioleLabs/game-motion-library#collections) 中另有 3 个预览动作 `strike-front-kick`、`strike-jump-kick`、`dance-victory`。这些动作及该库目录元数据适用 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)，分发时应保留 RavioleLabs 署名、来源、许可链接并注明改动。

## 8. 第三方 MIT 版权声明与许可全文

以下声明分别对应第 5 节的插件、第 6 节的 Shader、第 9 节的第三批着色器及第 10 节的第四批程序化特效参考。分发这些软件的副本或实质部分时，请一并保留相应版权声明、许可和免责声明。本项目原创部分的版权声明见 [LICENSE](LICENSE)。

```text
MIT License

Copyright (c) 2026 REEBOO Labs
Copyright (c) 2026 gennai
Copyright (c) 2026 jv18creator
Copyright (c) 2023-present GDQuest
Copyright (c) 2026 kelpekk | frogy
Copyright (c) 2026 GonchoMaster Industries
Copyright (c) VFX Sketchbook (Godot 4) Contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## 9. 第三批屏效与结界着色器（9 个 MIT，已合入）

下列 9 个着色器已经用户审核选用，正式合入 `game/assets/vfx_shaders/batch3/`，均为 MIT License。

| 上游与作者 | 文件 | 用途 |
|---|---|---|
| [Juicee](https://github.com/Kelpekk/Juicee) · kelpekk \| frogy | `shockwave.gdshader`、`radial_blur.gdshader`、`chromatic.gdshader`、`glitch.gdshader` | 全屏后处理脉冲（领域展开 / 阵法对顶 / 对顶碎裂 / KO），由 `game/scripts/combat/ScreenFxLayer.gd` 驱动 |
| [HYPER Magic Circle](https://godotshaders.com/shader/magic-circle-that-draws-itself-and-opens-into-the-ground/) · GonchoMaster Industries | `magic_circle_draw.gdshader` | 地面法阵自绘与开阵 |
| [Energy Shield with Hit Ripple](https://godotshaders.com/shader/energy-shield-with-hit-ripple/) · gennai | `energy_shield_ripple.gdshader` | 结界球命中涟漪 |
| [Shockwave Ring](https://godotshaders.com/shader/shockwave-ring-shader-expanding-ground-blast/) · gennai | `shockwave_ring.gdshader` | 地面扩散冲击环 |
| [Sword Slash Arc](https://godotshaders.com/shader/sword-slash-arc/) · gennai | `sword_slash_arc.gdshader` | 弧光斩击 |
| [Lightning Arc](https://godotshaders.com/shader/lightning-arc-shader-electric-arc-between-two-points/) · gennai | `lightning_arc.gdshader` | 两点间电弧 |

- **Juicee** 版权行按上游 [LICENSE](https://github.com/Kelpekk/Juicee) 记为 `Copyright (c) 2026 kelpekk | frogy`；本项目对 4 个全屏着色器做了适配修正（冲击波环纵横比、色散改像素单位、`hint_range` 仅用于标量等），原 MIT 许可保留。
- **HYPER Magic Circle** 版权行 `Copyright (c) 2026 GonchoMaster Industries`（https://gonchomaster.itch.io），来源 godotshaders.com。
- **gennai** 4 个着色器版权行 `Copyright (c) 2026 gennai`（https://gennai.itch.io），来源 godotshaders.com，与第 5 节三个 `_fx` 插件作者为同一人。
- 版权全文并入第 8 节 MIT 声明。

## 10. 第四批程序化特效与着色器参考（18 组 MIT，已接入）

本项目已合入第四批 15 个纯程序化 VFX/屏效模块（`FighterShieldFx.gd`、`AmbientButterflies.gd`、`DomainPortalAccent.gd`、`GroundSpikesFx.gd`、`VictoryFireworksFx.gd`、`StageFoliageFx.gd`、`CrystalClusterFx.gd`、`WindBannerFx.gd`、`FlowerFieldFx.gd`、`StageFlameFx.gd`、`WindTreesFx.gd`、`SkyCloudsFx.gd`、`StageWaterFx.gd`、`DomainRelicFx.gd`、`CutinDissolveFx.gd` 及 `ScreenFxLayer.gd` 反色闪帧）、14 个零外部贴图 GLSL 着色器（`hex_force_field.gdshader`、`butterfly_wing.gdshader`、`portal_swirl_accent.gdshader`、`wind_foliage.gdshader`、`crystal_gem.gdshader`、`wind_banner.gdshader`、`stylized_flower.gdshader`、`stylized_flame.gdshader`、`impact_invert.gdshader`、`wind_tree_canopy.gdshader`、`sky_clouds.gdshader`、`water_ripple_pool.gdshader`、`impossible_cube.gdshader`、`ui_dissolve.gdshader`）以及 1 个 MIT 适配后处理着色器（`batch3/speed_lines.gdshader`），设计与实现参考了以下 18 组已审 MIT 开源特效：

| 上游仓库 / 项目 | 作者 / 版权人 | 许可 | 参考内容与项目对应模块 |
|---|---|---|---|
| **VFX Sketchbook (Godot 4)**（`force_field_preview`） | VFX Sketchbook Contributors | MIT | 六边形力场护盾蜂巢结构与边缘辉光思路（`FighterShieldFx.gd` / `hex_force_field.gdshader`） |
| **GDQuest godot-shaders**（`ForceFieldDemo`） | GDQuest | MIT | 3D 球形力场 Fresnel 边缘过渡与脉冲扫描设计（`FighterShieldFx.gd` / `hex_force_field.gdshader`） |
| **VFX Sketchbook (Godot 4)**（`sketch:butterflies_particles`） | VFX Sketchbook Contributors | MIT | 舞台环境光蝶粒子轨迹与双翼扑动着色器思路（`AmbientButterflies.gd` / `butterfly_wing.gdshader`） |
| **VFX Sketchbook (Godot 4)**（`sketch:portal_preview`） | VFX Sketchbook Contributors | MIT | 领域漩涡门环面扭曲与旋转流光思路（`DomainPortalAccent.gd` / `portal_swirl_accent.gdshader`） |
| **VFX Sketchbook (Godot 4)**（`sketch:earth_attack_preview`） | VFX Sketchbook Contributors | MIT | 地面突刺爆发与岩刺序列涌出节奏（`GroundSpikesFx.gd`） |
| **VFX Sketchbook (Godot 4)**（`sketch:fireworks_preview`） | VFX Sketchbook Contributors | MIT | 胜利结算烟花绽放与多色粒子拖尾效果（`VictoryFireworksFx.gd`） |
| **GDQuest godot-shaders**（`gdq3d:WindGrassDemo`） | GDQuest | MIT | 舞台风动植被顶点摆动与风场波纹着色器思路（`StageFoliageFx.gd` / `wind_foliage.gdshader`） |
| **GDQuest godot-shaders**（`gdq3d:CrystalsDemo`） | GDQuest | MIT | 舞台晶簇折射高光与内部辉光着色器思路（`CrystalClusterFx.gd` / `crystal_gem.gdshader`） |
| **GDQuest godot-shaders**（`gdq3d:Flag3DDemo`） | GDQuest | MIT | 舞台旗帜风动波浪与纯程序化布料着色器思路（`WindBannerFx.gd` / `wind_banner.gdshader`，零外部贴图纯程序化重写） |
| **VFX Sketchbook (Godot 4)**（`sketch:flower_field`） | VFX Sketchbook Contributors | MIT | 舞台花海风摆与程序化花朵着色器思路（`FlowerFieldFx.gd` / `stylized_flower.gdshader`，零外部贴图纯程序化重写） |
| **GDQuest godot-shaders**（`gdq3d:StylizedFireDemo`） | GDQuest | MIT | 舞台火盆风格化火焰扰动与分层亮芯着色器思路（`StageFlameFx.gd` / `stylized_flame.gdshader`，零外部贴图纯程序化重写） |
| **GDQuest godot-shaders**（`gdq3d:InvertedColorsDemo`） | GDQuest | MIT | 重击/终结瞬间全屏反色闪帧着色器思路（`ScreenFxLayer.gd` / `impact_invert.gdshader`，零外部贴图纯程序化重写） |
| **[Juicee](https://github.com/Kelpekk/Juicee)**（`b3:juicee_speed_lines`） | kelpekk \| frogy | MIT | 全屏放射速度线后处理着色器（`game/assets/vfx_shaders/batch3/speed_lines.gdshader`，基于上游 MIT 适配） |
| **GDQuest godot-shaders**（`gdq3d:WindTreesDemo`） | GDQuest | MIT | 舞台风动树冠顶点摇曳着色器思路（`WindTreesFx.gd` / `wind_tree_canopy.gdshader`，零外部贴图纯程序化重写） |
| **GDQuest godot-shaders**（`gdq3d:Clouds2DDemo`） | GDQuest | MIT | 天空程序化云层漂移与光影着色器思路（`SkyCloudsFx.gd` / `sky_clouds.gdshader`，零外部贴图纯程序化重写） |
| **GDQuest godot-shaders**（`gdq3d:Water3DDemo`） | GDQuest | MIT | 舞台水池波纹反射与程序化水面着色器思路（`StageWaterFx.gd` / `water_ripple_pool.gdshader`，零外部贴图纯程序化重写） |
| **GDQuest godot-shaders**（`gdq3d:ImpossibleCubeDemo`） | GDQuest | MIT | 领域异象几何与不可能立方体视错觉着色器思路（`DomainRelicFx.gd` / `impossible_cube.gdshader`，零外部贴图纯程序化重写） |
| **GDQuest godot-shaders**（`gdq3d:Dissolve2DDemo`） | GDQuest | MIT | 领域特写 UI 噪声消融过渡着色器思路（`CutinDissolveFx.gd` / `ui_dissolve.gdshader`，零外部贴图纯程序化重写） |

- 除 `b3:juicee_speed_lines`（`speed_lines.gdshader`，基于 Juicee 上游 MIT 着色器适配）外，上述其余 17 组参考均以零外部贴图纯程序化方式重写，未直接引入上游贴图或二进制资产；全部上游 MIT License 版权声明与全文均已并入第 8 节。

## 附录：待审评估素材（尚未合入 game/）

第三批候选素材位于 `_asset_eval/batch3/`（Juicee 特效、Kenney 素材、额外动作 `anims/`、着色器 `shaders/` 及 `godot-4-free-vfx` 副本），连同 `_asset_eval/` 内其他上游评估副本（Burstsmith、Godot VFX Library、VFX Sketchbook、RavioleLabs 样例等）仍处于用户预览筛选阶段，**尚未合入 `game/`**，不计入上文署名清单。其中 9 个着色器已经用户审核选用并正式合入，署名见第 9 节。其余待正式选用并合入后，再按各自许可补充作者署名、上游链接与协议声明。

资产级速查署名另见 [game/assets/ATTRIBUTION.md](game/assets/ATTRIBUTION.md)。
