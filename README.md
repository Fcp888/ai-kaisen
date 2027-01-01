# AI 拟人乱斗 · AI 咒术回战 (`ai-kaisen`)

基于 **Godot 4.4.1** 与 **Blender 4.5.9 LTS** 制作的 3D 格斗游戏。支持离线对战和最多 4 人的局域网 ENet 联机，可选 1v1、2v2 或 4 人混战。

> **v0.17.0 · 双端正式版（Win64 + 瘦身版 Android APK）**
>
> 已发布安装包见 [GitHub Releases](https://github.com/Fcp888/ai-kaisen/releases)（自动保留最新 3 个版本）。Android APK 已通过签名与 20:9 布局回归，真机长时帧率与手机端蓝牙路由仍待物理手机复测。

- **5 张立体对战舞台**各有不同的高台、风柱与掩体，分别为星海神殿 / 浮空仙岛 / 霓虹算力塔 / 玄冰剑阁 / 青竹林谷。
- **6 首专属 BGM** 均可无缝循环，大厅和每张舞台各有一首；桌面端支持蓝牙/耳机优先自动重绑与设置页热切换。
- **7 档 AI** 可选新手、标准、困难、炼狱、宗师、魔王和镜影自学习。魔王有属性加成，镜影根据以往对局习惯调整打法并带时间衰减防过拟合。

## v0.17.0 本轮改动（三轮深度批判与角色差异化重构 + 零内联着色器 + 零 NC-SA 合规）

- **四角色彻底去同质化（八大维度全面分化）**　新增专属机制闭环（`WhaleBillingRules` 挂单拉扯结算 / `ClaudeVerdictRules` 真扇形消弹+审判破招 / `ChatgptDragonAura` 龙翼充盈强化 Q / `GeminiStarCombo` 3 层双星折射爆裂与疾速）、专属物理手感曲线（`CharacterFeelProfiles`）、专属 AI 战斗人格（`AiPersonaProfiles`）、专属程序化音色合成（`AudioCharSignature`，终结白龙娘零专属音效）、专属 3D 弹体剪影（补齐白龙娘龙炎光矛）、专属护盾/残影/高空圣物/脚下旋涡/命中火花/切入矢量徽记、HUD 血条/技能盘/雷达/选人卡主题与实时状态探针、以及 CC0 备用动作分化与骨骼气场姿态。
- **平衡实测收敛（36 场 `BalanceSim`）**　四角色胜率从 `72.2% vs 27.8%`（极差 `44.4%`）收敛至 **`44.4% / 55.6% / 44.4% / 55.6%`**（极差仅 **`11.2%`**），领域开启次数从 `5 vs 17` 收敛至 **`13 / 14 / 14 / 16`**。
- **工程与合规里程碑**　全仓 `244+` `.gd` **内联着色器清零（`19 → 0`）**；**彻底移除 `CC BY-NC-SA 4.0` 贴图**（`face_noise_direction.png` / `caustic_texture.png` / `water_shader.gdshader`，`star_shader.gdshader` 改纯程序化噪声）；`195/195` 生产脚本全部 `<= 450` 行；修复 `HudMechanicProbe` 分槽印记键名与 `remove_meta` / `get_meta` 守卫。
- **全量回归与双端发版**　13 项 Master QA 全绿通过（`MASTER_QA_RESULT=ALL_PASS`、`0` 脚本报错、`0` 着色器报错、`0` `ObjectDB` 泄漏），Win64 PCK 与 Android APK 剔除全部 QA 与独立 Demo 场景（`QA=0`）。

## v0.16.7 本轮改动（全仓真·100% 生产脚本 <= 450 行达成 + 5 项 MIT 纯程序化特效合入）

- **全仓真·100% 生产脚本 `<= 450` 行达成**　完成最后两份 `> 450` 行生产脚本瘦身：`AudioManager.gd`（`458 -> 401` 行，`+ AudioDeviceHelper.gd`）与 `MobileTouchControls.gd`（`454 -> 395` 行，`+ TouchLayoutHelper.gd`），同步将 `tools/gd_line_limits.json` 两者棘轮上限分别下调至 `411` 与 `405` 锁死成果。
- **5 项已审 MIT 纯程序化特效合入**　新增 5 组零外部贴图纯程序化特效（`WindTreesFx.gd`、`SkyCloudsFx.gd`、`StageWaterFx.gd`、`DomainRelicFx.gd`、`CutinDissolveFx.gd`）与 5 个独立着色器（`wind_tree_canopy.gdshader`、`sky_clouds.gdshader`、`water_ripple_pool.gdshader`、`impossible_cube.gdshader`、`ui_dissolve.gdshader`）。
- **全量回归验收**　13 项 Master QA 全绿通过（`MASTER_QA_RESULT=ALL_PASS`、`0` 脚本报错、`0` 着色器报错、`0` `ObjectDB` 泄漏），关键 GPU 截图复核全优，项目健康体检 `0 ERROR` 且 `0` 条瘦身提示。

## v0.16.6 本轮改动（全仓生产脚本 <= 450 行达成 + 结算勋章/竹林机位修复 + 5 项 MIT 特效合入）

- **全仓 100% 生产脚本 `<= 450` 行达成**　拆分最后一块 `> 450` 行生产脚本 `FighterVisuals.gd`（`519 -> 373` 行，`+ FighterGhostFx.gd`），同步将 `tools/gd_line_limits.json` 中 `FighterVisuals.gd` 棘轮上限由 `525` 下调至 `383` 锁死瘦身成果。
- **结算勋章居中与竹林机位修复**　`RankStamp.gd` 改用 `_draw()` 精确居中绘制「评价 S+ · 绝世压制」文字，修复纵向偏下问题；优化 `DynamicQaChoreography.gd` 青竹林谷偏心交锋遮挡机位。
- **5 项已审 MIT 特效与屏效合入**　新增 4 组零贴图纯程序化特效/屏效（`WindBannerFx.gd`、`FlowerFieldFx.gd`、`StageFlameFx.gd`、`ScreenFxLayer.gd` 反色闪帧）及 5 个独立着色器（`wind_banner.gdshader`、`stylized_flower.gdshader`、`stylized_flame.gdshader`、`impact_invert.gdshader`、`batch3/speed_lines.gdshader`）。
- **全量回归验收**　13 项 Master QA 全绿通过（`MASTER_QA_RESULT=ALL_PASS`、`0` 脚本报错、`0` `ObjectDB` 泄漏），6 张关键新 GPU 截图复核全优，项目健康体检 `0 ERROR`。

## v0.16.5 本轮改动（12 巨石瘦身与棘轮收紧 + 第 4 批程序化 VFX + 模式 A 范围门控）

- **技能范围门控（模式 A）**　仅对 `Q`/`R` 技能生效（超距无锁直射并正常进入冷却），`E/小7` 与 `F/小8` 领域展开保持 100% 原样。
- **12 个生产大文件彻底拆分瘦身**　`FighterController`、`ArenaMain`、`StageProps`、`FighterAI`、`MainMenu`、`HUD`、`ParkourController`、`VfxLibrary`、`NetworkManager`、`DomainCutin`、`MenuLanPage`、`MenuRosterPage` 全部压至 `<= 427` 行，同步下调 `tools/gd_line_limits.json` 棘轮门禁上限至 `<= 437` 行封死瘦身成果。
- **第四批程序化 VFX 与着色器接入**　合入 7 组已审程序化特效模块（`AmbientButterflies`、`VictoryFireworksFx`、`FighterShieldFx`、`GroundSpikesFx`、`DomainPortalAccent`、`StageFoliageFx`、`CrystalClusterFx`）及 5 个零外部贴图 GLSL 着色器。
- **全量回归验收**　完整 13 项 Master QA 全绿通过（`MASTER_QA_RESULT=ALL_PASS`、`0` 脚本错误、`0` `ObjectDB` 泄漏）。

## v0.16.4 本轮改动（Wave M 视觉与打击感精修）

- **受击姿态与打击特效精修**　强化腹击弯腰 `gut_fold` 姿态表现，同步升级受击花火粒子与纤细通透冲击波层次，提升命中瞬间的张力与通透度。
- **多重领域对抗视觉收敛**　将 3/4 人领域对抗中央 3D 浮字分级为「三角共振！/四极湮灭！」，并收敛干涉核心白光过曝，保持混战中心画面清晰可读。

## v0.16.3 本轮改动（受击分层与多重领域对抗 + 视觉/UI 层级修复 + QA 瘦身）

- **战斗手感与多重领域对抗**　完善受击分层反馈与倒地起身无敌保护，杜绝起身压制连死；新增 3/4 人多重领域对抗机制「三角共振 / 四极湮灭」，覆盖多方同步展开时的博弈演出与结算逻辑。
- **角色/贴墙视觉与 HUD 层级修复**　修复贴墙脚圈穿模与偏移问题，补充角色 Fresnel 缘光增强立体轮廓；调整 `ScreenFxLayer` 渲染层级低于 HUD，全屏特效不再糊掉界面文字与控件。
- **工程瘦身、文档与独立预览**　完成 `AllCharsCombatQA` / `DomainModesQA` / `ResponsiveLayoutQA` / `StageVisualQA` / `FighterVisuals` 等脚本全量瘦身并收紧棘轮门禁；新增动作优化复盘文档 `MOTION_OPTIMIZATION_LESSONS.md` 与独立可游玩的 `预览_技能范围Demo.bat`。

## v0.15.8 / v0.15.9 本轮改动（全链路性能与稳定性精修 + 领域/输入/KO 缺陷修复）

- **v0.15.8（Wave 3 全链路性能与交互精修，`0a50edf`）**　围绕 `FighterAI`、`DomainOverlay`、`StageProps`、`NetworkManager`、`Projectile`、`HUD` 与 `MainMenu` 7 个核心模块完成帧率减负、领域与弹体生命周期加固、联机同步优化及主菜单/HUD 交互打磨。
- **v0.15.9（Wave 4 核心战斗修复与舞台/过场/设置优化，v0.15.9 整体 QA 待验）**
  - **核心战斗与主控（Batch 1，已通过 Master QA 13 项门禁）**：修复 ChatGPT 开放领域 `overload_timer` 在下一物理帧被封闭结界清理逻辑误清零的问题；修复同帧 `dodge + jump` 缓冲输入在第 0 帧立即吞掉闪避；补齐 2v2/4P 中途 KO 时领域状态、护盾、深度思考与环绕光球的完整清理；优化 `FighterController` 与 `ArenaMain` 物理帧热路径、结算释放鼠标捕获及退房/重开/离树回收。
  - **舞台、过场、设置与回归用例（Batch 2，QA 待验）**：`ArenaBuilder` 共享 48 段边界盒形状并复用风柱底盘与超大场星环材质，在移动/低配画质下精简地板着色器法线采样与噪声阶数；`DomainCutin` 增强四角色封闭/开放/对顶视觉区分、空闲期关闭 `_process` 并补齐中途打断后的节点变换复位；`SettingsPanel` 拦截无变更冗余写盘与滑块拖动高频 I/O；`CombatMechanicsQA` 新增 Wave 4 三项核心缺陷的确定性回归校验。

## v0.15.7 本轮改动（动态镜头与混音层次 + 角色演出与 4P 选敌飘字 + 联机大厅/HUD/训练房与触控精修）

- **动态战斗镜头、全屏冲击与动态混音**　`ArenaCameraRig` 接入临界阻尼弹簧 FOV 冲击（冲刺/空闪/重击/领域/KO 均零过冲）与球扫防穿墙滞回避障，4P 切锁镜头平滑追踪且严格尊重第一人称/越肩/第三人称个人设置；`AudioManager` 启动期自合成 4 路低延迟战斗激励音（空闪气流 / 完美闪避清鸣 / 挑飞上扫 / 残血双拍心跳），配连击音高递进与领域/对顶/KO 分级 BGM 避让自动恢复（保留蓝牙自动重绑）；`ScreenFxLayer` 与 `HudScreenEffects` 新增边缘色散速度线、领域对顶双色流光与低血呼吸暗角（全着色器 0 反序 `smoothstep`、0 泄漏）。
- **角色个性演出、4P 环状选敌与防重叠飘字**　`FighterVisualPose` 与 `FighterAnimDriver` 为四角色建立独立待机呼吸、奔跑倾角/转向侧倾、落地压缩缓冲、开场起势与胜利循环姿态，打通闪避↔跳跃↔空闪↔攻击顺滑衔接；`ArenaTargeting` 在 4P 混战中按方位角环状遍历全部对手（交叉跑位不卡同一人），优化自由视角准心软锁与大转镜硬锁接管；`ArenaPopups` 引入投影空间分列防重叠与阻尼弹跳，高强度混战数字依然清晰；`ArenaMatchFlow` 收口开场/平局/KO 流程与联机房主权威护栏。
- **联机大厅、战斗 HUD、小地图、训练房与手游触控**　`MenuLanPage` 新增 UDP 扫描雷达信标、固定底栏与满房禁用态，修复与选人页共享 `root.resized` 静态回调的重复信号报错；`MenuRosterPage` 与 `MenuShowcase3D` 新增 7 档色彩统一、勾选标记、机制徽章与丝滑转台入场阻尼；`SkillDisc` / `HudCombo` / `MinimapRadar` / `HudTrainingPanel` 补齐冷却就绪闪环、「缺蓝」预警、`SSS` 连段衰减条、封闭(`17.5m`)/开放(`25.5m`) 结界与高低差 `▲/▼` 标识、8 类受击实时遥测；`MobileTouchControls` 升级跳/空闪纵向拇指列与豆点/「空闪」实时状态同步。

## v0.15.6 改动（全链路打击特效 + 7 档智能 AI + 5 舞台氛围）

- **8 类受击全链路 VFX/SFX 与角色战中视觉反馈**　将 8 类受击类型（轻击 / 重击终结 / 空中挑飞 / 远程弹幕 / 激光多段灼烧 / 冲击波 / 护盾格挡 / KO 终结）贯通到 `ArenaHitFeedback`、`ArenaCombatFx`、`VfxLibrary`、`SkillKits` 与 `Projectile`；新增 4 角色差异化施法起手脉冲与弹道爆裂层次（白龙娘 E 同步保留电弧打击与白金音爆环）；`FighterVisuals` 补齐完美闪避爆发环、高连击微光气场与低血脉冲警示（0 共享材质污染、0 泄漏）。
- **7 档战术 AI 与混合领域 / 2v2 / 4P 深度博弈**　`AiDomain` 与 `AiTactics` 彻底消除全局领域硬编码，按 AI 己方槽位封闭/开放形态与敌方实时结界动态决策（封闭近身抓圈、开放风筝压迫、吃敌开放领域主动脱圈卸减益）；高档 AI 融合闪避→跳取消、空中闪避与浮空追击；`TEAM_2V2` 支持队友拆火救援与分散防吃 AoE，`FFA_4P` 支持残血收割、被围脱战与晶石争夺。
- **5 张立体舞台氛围精修与零告警多进程联机压测**　全面精修 5 舞台高台可攀爬沿边微光导引、风柱/刻度环融合、景深氛围与 `StageProps` 低血预警/晶石光环（远景禁投阴影、移动端友好、0 反序 `smoothstep`）；清零 `Lan4PlayerStressTest` C4 退出音频残留告警，5/5 多进程 ENet 套件全部零警告零泄漏通过。

## v0.15.5 改动（全模式联机大修 + 闪避跳跃双向衔接 + 差异化受击动作 + 镜头自定义）

- **局域网全模式（1v1 / 2v2 / 4P FFA）彻底修复**　修复中文 Windows `(首选)` 掩码解析、多网卡独立广播 + `239.255.27.89` 组播 + `/24` 主动探活单播回包（同 WiFi / 手机热点自动搜房，断线失败回联机页自动恢复搜房）；房主权威模拟并同步全部联机 AI（不再站桩、客机不重生成 AI、死亡可靠同步）；房主权威结算伤害/蓝量大招扣减/散热核心过载/唯一胜负（根治 1v1 双赢、幽灵 AI 与客机白嫖大招）；每名玩家与 AI 槽独立选择封闭（17.5m）或开放（25.5m）领域且同局共存（特写角标、结界壁与 HUD 开场横幅全部按真实槽位渲染）；大厅支持为每个 AI 槽单独指定角色、7 档难度与领域形态，退房槽位压缩六数组整体平移不错位。
- **闪避 ↔ 跳跃双向即时衔接**　移除闪避→跳跃 0.14s 前置硬锁，闪避第 1 帧起随时可跳取消（自动回收闪避无敌/收势残留并封顶 2 倍水平惯性），修复贴墙蹬墙宽限期内键盘/触屏闪避按跳被吞键；空中起跳、上升、下落、二段跳全阶段可即时空闪并衔接二段跳。
- **战斗动作表现与 8 类 × 4 方向差异化受击反馈**　在 `CombatFeelConfig.gd` 建立数据驱动 8 类受击体系（轻击 / 重击终结 / 空中挑飞带低重力滞空 / 远程弹幕 / 激光多段不重播防鬼畜 / 范围冲击波 / 护盾格挡 / 致命 KO），配合 `FighterSkeletonRig` 新增 `HitImpulseModifier` 实现前/后/左/右四方向胸椎与头部叠加骨骼脉冲、根弹簧冲量与 4 角色普攻节奏差异化。
- **战斗朝向、4P 切敌、鼠标自由镜头与个人镜头设置**　修复 4P 混战双击 `Tab` 锁死同一目标（方位角顺次轮换 + 滚轮 / `G` 切敌）；新增鼠标自由镜头 + 视野内冰青软锁准星；新增 `CameraSettingsPanel`（第三人称 / 越肩 / 第一人称 + 低中高机位 + 距离 + 灵敏度 + Y 轴反转，支持 `F4` 与设置页进入）；克劳德领域漩涡传送门切为橙红主色；完成 `ArenaMain` / `FighterController` / `FighterAI` 二期核心模块化拆分。

## v0.15.4 改动（架构模块化大重构 + 黑闪弧光斩 + 安卓包无损减重）

- **三大巨石文件彻底拆分（+43 个高内聚子模块）**　`HUD.gd`（4,734→1,497 行，拆出 `ui/hud/` 23 模块）、`MainMenu.gd`（3,349→1,133 行，拆出 `ui/menu/` 8 模块）、`ArenaBuilder.gd`（3,191→1,030 行，拆出 `arena/builder/` 10 模块），彻底解除单文件耦合。
- **数据单源与新角色扩展基座**　新建 `CombatIds.gd`（统一角色 ID、技能槽位 `Q/E/R/F`、舞台 ID、碰撞层位掩码）与可插拔 `SkillKits.gd`；清除 `MainMenu.gd` 5 份旧重复兜底字典；`check_project_health.py` 新增 README 版本一致性强校验。
- **黑闪与重击弧光斩接入**　将第 3 批 MIT 零贴图着色器 `sword_slash_arc.gdshader` 接入 `VfxLibrary.spawn_sword_slash_arc()`，重击终结与黑闪暴击触发红黑/主题色新月斩弧（0 泄漏、0 反序 `smoothstep`）。
- **出包瘦身与纯净打包**　`export_presets.cfg` 正式排除 44 个 QA 场景与测试脚本；`tools/optimize_face_patch_imports.py` 将 5 张微小眼皮/嘴唇副贴图上限设为 512px（保留 4 张主体 2048×2048 贴图画质不变），安卓 APK 与移动显存立减约 12.5 MB。

## v0.15.3 改动（两轮 Codex 深度优化 + 老兵全维度验收）

- **战斗手感与防穿模 / 防吞技能**　接入联机/4P 安全的**局部顿帧（Local Hitstop）**与黑闪暴击脉冲（绝不拉慢全局时间）；基于几何的 `ObstacleSight` 实现小掩体绝不穿模、大型建筑完全遮挡拦截 / 1~2 身位擦边放行、高台屋顶陡角防穿楼板；施法前摇被打断或失败 100% 退还 CD/MP/大招；90° 建筑边角辅助登台根治卡角，`2 段连跳 + 1 空闪` 配左下三态指示器 `连跳 ●● 空闪 ●`。
- **第 3 批特效与视觉精修**　领域展开与阵法对顶融入全屏冲击波、径向模糊、色散、自绘法阵、六角结界球、冲击环与正交化对顶电弧（253 处 `smoothstep` **0 处反序**）；领域对顶压制背景横幅防叠字、立绘羽化融合、主界面动态舞台数、结算与历史战绩伤害统一取整。
- **AI 绕障与全 5 舞台平衡**　全角色 AI 参数收归 `GameState.CHARACTERS` 单源，新增帧级视线缓存与 `test_move` 绕障；48 场全 5 舞台 `BalanceSim` 实测 4/6 组两两对局打成 **4-4 绝对均势**（100% KO、0 泄漏）。
- **零内存泄漏与安装包瘦身**　全局清零所有游离 `SceneTreeTimer`（7 套无头 QA + 28 张 GPU 截图 + 平衡模拟全部 **0 `ObjectDB` 泄漏**）；移动端精简结界顶点数 ~55% 并关闭远景装饰阴影；排除 QA 测试脚本与未引用解包废图出包。

**v0.15.3 回归实测**　`CombatMechanicsQA 330/330`、`UiSystemsQA 183/183`、`MobileAndHudQA 115/115`、`DomainModesQA 85/85`、`ResponsiveLayoutQA 39/39`、`AllCharsCombatQA 20/20 (80 技能 + 5 舞台 7 档 AI 掩体)`、`StageParkourTest 9/9`、`VisualQA + StageVisualQA 28/28`。

## v0.15.1 历史改动

- **AI（C53）**　`FighterAI.gd` 按偏心封闭结界的实际范围和捕获名单判断是否被困。超大场追击时，AI 会在 `24–48m` 间穿插预判 Q，开大前检查目标距离。
- **舞台（C54）**　4.5× 超大场新增半径 `17.5m / 35m` 的同心距离刻度环，不带碰撞体。星海神殿采用 GDQuest4 幻彩星轨 Shader。
- **雷达与技能（C55）**　圆形小地图按实际圆心和半径显示偏心领域。封闭结界用实线，开放领域用脉冲虚线，圈外玩家的本机标记带橙色警示环。技能 `6`（`E` 的配置别名）悬停显示技能名，就绪时短闪 `0.24s`。
- **战斗动作（C56–C59）**　`Cc0AnimLoader.gd` 运行时挂载 8 条已审查的 CC0 动作，保留现用 4 个角色 `.glb` 原文件。5 条直接用于战斗，分别是 `Q/5` 施法起手（`Spell_Simple_Enter`）、`F` 开领域、`Dodge` 前闪避（动画约 `0.38s`）、忍者起跳和落地。
- **工程检查与预热（C61–C64）**　`check_project_health.py` 扩展扫描至 `addons/` 和 `assets/vfx_shaders/`，共检查 22 个 Shader 文件、213 处 `smoothstep`，反序 0 处。`CombatFeelConfig` 支持动态注册和注销角色反馈配置，`VfxLibrary` 预热核心战斗特效。

**回归实测**　`CombatMechanicsQA 166+`、`MobileAndHudQA 93/93`、`DomainModesQA 67/67`、`AllCharsCombatQA 12/12`、`UiSystemsQA 132/132`、`ResponsiveLayoutQA 35/35`、`StageParkourTest PASS`、`LAN4 4/4`。

## v0.15.0 改动（C26–C49）

- **触控与组队（C26–C30）**　在【设置】里可单独开关「触觉震动」，重启后保留选择。2v2 中 AI 与队友相距不足 1.5 米时会尝试向侧面散开。房主有多张网卡时，大厅和邀请口令优先选用常见 WiFi 私网地址。
- **移动端稳定性（C31–C41）**　补充触控、键位、攀岩、领域过场和战绩读取等场景的异常处理与回归检查。
- **打击手感（C42–C46）**　[CombatFeelConfig.gd](game/scripts/combat/CombatFeelConfig.gd) 按连击段数、角色技能和弹体类型配置顿帧、镜头、音效与火花。技能 2（`E`）强化了施法冲击环、地面波纹和镜头反馈。配置别名 `KP_6` 与小键盘 `6` 的实际绑定有区别，见「操作按键」。
- **5 组 MIT 3D 特效（C47–C49）**　近战加入斩击和白芯火花，施法与命中可见天蓝闪电冲击波、紫白螺旋漩涡门和暗紫能量爆裂。能量晶石带光柱，拾取时闪烁。青竹林谷与星海神殿增加萤火。开启「流畅画质」会减少特效。
- **Android 测试包**　已配置仅含 `arm64-v8a` 的 Android 导出预设，文末提供 Debug APK 构建步骤。

---

## 游戏截图与触控预览（Godot 4.4.1 GPU 实时渲染 · 1440×810）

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

## 历史更新（最近三次）

- **v0.14.3** **反开领域霸体修复 + 全链路 6 项深层实机 Bug 清零里程碑（`v0.14.1–v0.14.3`）**：彻底修复敌方先开领域后、己方后手开大 `0.24s` 抬手期被敌方领域跳伤/沉默/扣费打断并白吞大招的致命 Bug，新增「领域反制 · 阵法对顶」专属全屏过场与脚下冲击波，拦截对顶中/友方领域内误按浪费大招；同步修复 Bo3 换局与受击/KO 攀岩状态残留、第 1 局 `READY` 1.6s 偷跑、4P/2v2 局域网 3/4 号玩家位置同步广播与房主「再来一局」客户端同步重开、手机触控模式开设置/键位面板防底层抢点击与卡摇杆，以及 2v2/4P 多人战下 Gemini/Claude 领域与 R 技能多目标覆盖及防鞭尸（全 7 组自动化 QA `CombatMechanicsQA 78/78`、`MobileAndHudQA 52/52`、`DomainModesQA 54/54`、`ResponsiveLayoutQA 35/35`、`AllCharsCombatQA 12/12` + 4 进程 ENet 压测 0 错 0 泄漏）。
- **v0.14.0** **Codex `gpt-6.3-astra` 联机发现升级 + 真 Bug 修复 + 手机端细节收口里程碑（`v0.13.6–v0.14.0`）**：局域网 UDP 房间广播补齐结界类型（`封闭/开放`）、场地规模（`1×/4.5×`）与实时人数（如 `2/4人`），大厅房间卡支持 44px 触控高度与长名称省略；修复 `SkillDisc` 缺蓝标题色缓存 Bug 与 `ParkourController` 攀岩射线误撞角色层 Bug（限定仅扫 layer 1 地形）；新增手机局内一键静音按钮（`♪ 音 / ♪ 静`）、4P/2v2 侧边卡 `[封]/[载]/[盾]` 实时标签与顶栏存活计数、弹道对拼/破弹 3D 飘字与重弹震屏、`DomainCutin` 手机触屏跳过与攀岩体力三阶预警色（全 7 组自动化 QA **`370+`** 项 + 4 进程真 ENet 压测 + 18 图实渲染全绿 0 泄漏）。
- **v0.13.5** **Codex `gpt-6.3-astra` 实战信息可读性 + 打击手感 + 全弹窗跨端巡检里程碑（`v0.13.1–v0.13.5`）**：全局统一 `GameState.APP_VERSION` 单真源，战绩系统新增连胜计数与 `S+` 勋章统计、`HistoryOverlay` 适配 720p 手机屏边距并去除弹窗 `Esc` 键帽；顶部血条新增封禁/过载/护盾实时倒计时徽章；极限闪避新增青金冲击环、55ms 离线微顿帧与战斗播报，护盾减伤新增青光圆环、金属音效与防刷屏提示；领域徽章新增 `[封闭]/[开放]` 标签、实时倒计时与最后 1.25s 收束金边预警；双领域对顶条新增实时占比（如 `65% · 3.4s · 35%`）与领先金色箭头；`ResponsiveLayoutQA` 扩至 **`34/34`** 覆盖全部弹窗与对顶条零重叠（累计自动化回归 **`355` 项**全绿 0 泄漏）。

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

- **技能 2 和技能 3 的区别**　初始绑定中，`E` / 小键盘 `7` 释放技能 2，`R` / 小键盘 `6` 释放技能 3。`CombatFeelConfig.gd` 把 `6`、`KP_6` 当作 `E` 的配置别名，只用于查找反馈参数。切换预设或重绑后以【键位设置】为准。
- 用 `WASD` 或方向键移动，`空格` 跳跃、二段跳或蹬墙，`Shift` 闪避，`G` 切换目标，解除锁定后用 `Alt + 鼠标` 调整视角。
- 局内按 `Esc` 打开设置（单机暂停，联机继续），按 `F1` 查看或收起技能卡。

## 局域网联机（最多 4 人）

1. 所有人连接同一 WiFi 或手机热点。房主点击【创建房间】，选择舞台和赛制。
2. 其他人进入联机页，点击自动发现的房间即可加入，无需输入 IP。找不到时点【刷新房间】（UDP `27891`），或展开【手动直连加入】输入房主局域网 IP（UDP `27890`）。
3. 各自选好角色，由房主点击【开始联机对战】。

房主点【复制邀请】后，其他人可用【粘贴识别】提取 IP。地址排序根据网段推测，连不上时请核对房主当前 WiFi 的 IPv4。`127.0.0.1` 仅限本机。详见[战斗手册](docs/COMBAT_GUIDE.md)第 6 节。

## 本地运行与打包

### Windows

- 可从 [GitHub Releases](https://github.com/Fcp888/ai-kaisen/releases) 下载 Windows 免安装压缩包。双击 `启动游戏.bat` 优先启动 `build\AI娘化3D角斗场.exe`，找不到时尝试调用 `tools\godot\` 下的便携版 Godot。源码仓库不含编辑器，可用 Godot 4.4.1 打开 `game/project.godot`。
- 需要重新导出单文件 Windows `.exe` 时，运行 `tools/fetch_win_templates.py`（HTTP Range 仅拉取 Windows x86_64 导出模板，约 61 MB）后双击 `导出独立EXE.bat`。
- 配套文档与校验工具：[docs/COMBAT_GUIDE.md](docs/COMBAT_GUIDE.md)（全数值与机制手册）、`tools/check_project_health.py`（资源/着色器/署名体检）、`game/scenes/AllCharsCombatQA.tscn`（48 项技能回归）、`game/scenes/Lan4PlayerStressTest.tscn`（4 进程 ENet 压测）、`game/scenes/BalanceSim.tscn`（传入 `--rounds=3` 模拟 36 场）。

### Android · arm64-v8a Debug APK

1. 准备 Godot 4.4.1 及同版本 Android 导出模板、OpenJDK 17 和 Android SDK（Platform 34、Build-Tools 34.0.0、Platform-Tools）。在编辑器设置的「导出 → Android」中配置 JDK、SDK 和调试签名库。可参考 [Godot 4.4 Android 导出指南](https://docs.godotengine.org/en/4.4/tutorials/export/exporting_for_android.html)。
2. [Android 预设](game/export_presets.cfg) 使用预编译模板、横屏和包名 `com.aikaisen.arena`。要测试手机震动，先确认导出预设勾选 [VIBRATE 权限](https://docs.godotengine.org/en/4.4/classes/class_input.html#class-input-method-vibrate-handheld)。当前预设仅显式声明网络相关权限。
3. 在仓库根目录打开 PowerShell，按实际安装位置调整编辑器路径，再执行以下命令。输出文件名由命令指定。

```powershell
New-Item -ItemType Directory -Force -Path .\build | Out-Null
& ".\tools\godot\Godot_v4.4.1-stable_win64_console.exe" --headless --path game --export-debug "Android" "../build/AI-Kaisen-Android-debug.apk"
```

输出为 `build\AI-Kaisen-Android-debug.apk`，供 64 位 ARM 安卓设备调试。安装、触控、震动、帧率与跨设备 WiFi 对战仍需真机验证。

### GitHub Releases 保留策略

**至少保留最新 3 个版本，超出 3 个版本的旧 Release 自动清理。** 按发布时间排序，预发布计入，草稿不计入。发布流程调用 `tools/prune_github_releases.py` 时，默认只预览，带 `--apply` 才执行清理，默认保留 Git 标签。

## 致谢与许可
- **本项目原创代码与脚本**：[MIT License](LICENSE)。
- **3D 角色模型**（`whale-adult`、`claude-adult`、`chatgpt-adult`、`gemini`）：**Manny / [ningfangtianwai-pixel](https://github.com/ningfangtianwai-pixel)**，[AI Girls 3D](https://github.com/ningfangtianwai-pixel/ai-girls-3d)（[CC BY 4.0](assets/LICENSE_CC_BY_4.0.txt)），完整署名与修改说明见 [ATTRIBUTION.md](ATTRIBUTION.md) 与 [assets/ATTRIBUTION.md](assets/ATTRIBUTION.md)。
- **动作库参考**：[Kinemiq/free-game-animations](https://github.com/Kinemiq/free-game-animations)（CC0 1.0）。
- **战斗动作**　Quaternius UAL 与 Kay Lousberg 的 KayKit Character Animations（CC0-1.0）。
- **特效与素材许可**　5 组 3D 特效插件和 GDQuest 的两个 Shader 采用 MIT。配套贴图 `face_noise_direction.png` 与 `caustic_texture.png` 采用 [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)，**商用前需替换**。插件、贴图及动作的作者和许可见 [ATTRIBUTION.md](ATTRIBUTION.md) 第 5–8 节。
- **引擎与工具**：Godot 4.4.1（MIT）；Blender 4.5.9 LTS（GPL）。
- **品牌声明**：角色名称仅用于同人创作主题识别，不代表各 AI 品牌官方出品或背书。
