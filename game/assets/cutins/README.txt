# 领域展开外挂动画/过场视频投放槽

本目录用于后续直接放入外部制作的「领域展开」动画，无需修改代码即可自动识别并播放。

## 方式 A：视频过场动画（推荐）
- 格式：Ogg Theora (`.ogv`)（可用 ffmpeg 转换：`ffmpeg -i in.mp4 -c:v libtheora -q:v 7 -c:a libvorbis -q:a 5 out.ogv`）
- 推荐分辨率：`1440x810`（16:9），时长建议 `2~4s`（最长 `6s` 自动结束，按任意键或点击可跳过）
- 文件名（放入本目录或 `%APPDATA%\Godot\app_userdata\AI拟人乱斗 · AI咒术回战\cutins\`）：
  - 小鲸鲸 · 按量计费：`whale_domain.ogv`
  - Claude · 合规审查：`claude_domain.ogv`
  - ChatGPT · 算力碾压：`chatgpt_domain.ogv`
  - Gemini · 多模态星穹：`gemini_domain.ogv`

## 方式 B：角色自定义 3D 骨骼动作
- 在对应角色 `.glb` 的 `AnimationPlayer` 中新增名为 **`Domain_Custom`** 的动画剪辑（30fps）。
- 检测到 `Domain_Custom` 时，控制器会自动优先播放它，替代内置的 `Domain_Pose`。
