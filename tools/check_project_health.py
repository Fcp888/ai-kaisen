#!/usr/bin/env python3
"""项目静态体检与 RTX 5060 Vulkan 着色器红线脚本（纯 Python 3 标准库，只读不改文件）。

用法：
    python tools/check_project_health.py

退出码：
    0 —— 全部检查通过（无 ERROR）
    1 —— 存在任意 ERROR
"""

from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path
from typing import List, Tuple

# 确保在 Windows GBK 控制台或重定向管道下输出中文也不会触发编码异常
for _stream in (sys.stdout, sys.stderr):
    if hasattr(_stream, "reconfigure"):
        try:
            _stream.reconfigure(encoding="utf-8", errors="replace")
        except (ValueError, OSError):
            pass

PROJECT_ROOT = Path(__file__).resolve().parent.parent
GAME_DIR = PROJECT_ROOT / "game"

REQUIRED_LICENSE_FILES = (
    "LICENSE",
    "ATTRIBUTION.md",
    "assets/ATTRIBUTION.md",
    "assets/LICENSE_CC_BY_4.0.txt",
)

ASSET_MANIFEST_SPECS = (
    ("模型 GLB", "game/assets/models", "*.glb"),
    ("CC0 动画 GLB", "game/assets/animations_cc0", "*.glb"),
    ("音频 WAV", "game/assets/audio", "*.wav"),
    ("立绘 PNG", "game/assets/portraits", "*.png"),
)

# 十进制/科学计数法数字字面量（与 Python float() 可解析的字面量范围一致）
NUM_LITERAL_RE = re.compile(r"[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?")

# res:// 引用（在已剔除注释的字符串字面量内部匹配，遇到引号/括号/空白/拼接符即停止）
RES_REF_RE = re.compile(r"res://[^\s\"'`\)\]\},;<>\\]*")

SMOOTHSTEP_RE = re.compile(r"\bsmoothstep\s*\(")

# 用于区分“内嵌着色器/着色器片段”与普通多行文本的特征
GLSL_HINT_RE = re.compile(
    r"\b(shader_type|uniform|varying|void|vec[234]|mat[234]|ALBEDO|EMISSION|ALPHA|VERTEX|FRAGCOORD)\b"
)


class StringLiteral:
    __slots__ = ("raw", "content_start", "end_pos", "is_multiline")

    def __init__(self, raw: str, content_start: int, end_pos: int, is_multiline: bool) -> None:
        self.raw = raw                  # 字符串内部原始文本（未反转义，保证字符偏移与源文件一致）
        self.content_start = content_start  # 内部文本在整份文件中的起始字符偏移
        self.end_pos = end_pos          # 闭合引号之后的字符偏移
        self.is_multiline = is_multiline


def iter_project_files(base_dir: Path, suffixes: Tuple[str, ...]) -> List[Path]:
    """递归收集指定后缀文件，跳过 .godot/.git 等缓存与版本控制目录。"""
    if not base_dir.is_dir():
        return []
    skip_dirs = {".godot", ".git", ".hg", ".svn", "__pycache__"}
    found: List[Path] = []
    for dirpath, dirnames, filenames in os.walk(base_dir):
        dirnames[:] = sorted(d for d in dirnames if d not in skip_dirs)
        for name in sorted(filenames):
            if name.endswith(suffixes):
                found.append(Path(dirpath) / name)
    return sorted(found, key=lambda p: str(p).lower())


def rel_posix(path: Path) -> str:
    return path.resolve().relative_to(PROJECT_ROOT.resolve()).as_posix()


def extract_gd_strings(text: str) -> List[StringLiteral]:
    """提取 GDScript 字符串字面量（自动跳过 # 行注释，支持 \"\"\" / ''' / 单引号 / 双引号 / r 原始字符串）。"""
    literals: List[StringLiteral] = []
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if ch == "#":
            nl = text.find("\n", i)
            i = n if nl == -1 else nl
            continue
        if ch in ('"', "'"):
            is_raw = i > 0 and text[i - 1] == "r" and (i < 2 or not (text[i - 2].isalnum() or text[i - 2] == "_"))
            quote = ch
            if text.startswith(quote * 3, i):
                delim = quote * 3
                content_start = i + 3
                j = content_start
                while j < n:
                    if not is_raw and text[j] == "\\":
                        j += 2
                        continue
                    if text.startswith(delim, j):
                        break
                    j += 1
                content_end = min(j, n)
                end_pos = min(j + 3, n) if j < n else n
                literals.append(StringLiteral(text[content_start:content_end], content_start, end_pos, True))
                i = end_pos
                continue
            content_start = i + 1
            j = content_start
            while j < n:
                c = text[j]
                if not is_raw and c == "\\":
                    j += 2
                    continue
                if c == quote or c == "\n":
                    break
                j += 1
            content_end = min(j, n)
            end_pos = min(j + 1, n) if j < n and text[j] == quote else content_end
            literals.append(StringLiteral(text[content_start:content_end], content_start, end_pos, False))
            i = end_pos
            continue
        i += 1
    return literals


def extract_tscn_strings(text: str) -> List[StringLiteral]:
    """提取 .tscn 中非注释行的双引号字符串字面量（.tscn 以 ; 作为注释起始）。"""
    literals: List[StringLiteral] = []
    line_offset = 0
    for line in text.splitlines(keepends=True):
        stripped = line.lstrip()
        if stripped.startswith(";") or stripped.startswith("#"):
            line_offset += len(line)
            continue
        i = 0
        n = len(line)
        while i < n:
            if line[i] == '"':
                content_start = i + 1
                j = content_start
                while j < n:
                    if line[j] == "\\":
                        j += 2
                        continue
                    if line[j] == '"':
                        break
                    j += 1
                content_end = min(j, n)
                end_pos = min(j + 1, n) if j < n and line[j] == '"' else content_end
                abs_start = line_offset + content_start
                literals.append(
                    StringLiteral(line[content_start:content_end], abs_start, line_offset + end_pos, False)
                )
                i = end_pos
                continue
            i += 1
        line_offset += len(line)
    return literals


def mask_glsl_comments(code: str) -> str:
    """将 GLSL 的 // 与 /* */ 注释替换为等长空白（保留换行），保证后续行号与偏移精确不变。"""
    chars = list(code)
    i = 0
    n = len(chars)
    while i < n:
        if code[i] == "/" and i + 1 < n and code[i + 1] == "/":
            while i < n and chars[i] != "\n":
                chars[i] = " "
                i += 1
            continue
        if code[i] == "/" and i + 1 < n and code[i + 1] == "*":
            chars[i] = " "
            chars[i + 1] = " "
            i += 2
            while i < n:
                if code[i] == "*" and i + 1 < n and code[i + 1] == "/":
                    chars[i] = " "
                    chars[i + 1] = " "
                    i += 2
                    break
                if chars[i] != "\n":
                    chars[i] = " "
                i += 1
            continue
        i += 1
    return "".join(chars)


def split_smoothstep_args(code: str, open_paren_idx: int) -> Tuple[List[str], int]:
    """从 '(' 的下标开始做括号配对，按顶层逗号切分参数。返回 (参数列表, 闭合括号下标)。"""
    args: List[str] = []
    depth = 0
    arg_start = open_paren_idx + 1
    i = open_paren_idx
    n = len(code)
    while i < n:
        c = code[i]
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
            if depth == 0:
                args.append(code[arg_start:i].strip())
                return args, i
        elif c == "," and depth == 1:
            args.append(code[arg_start:i].strip())
            arg_start = i + 1
        i += 1
    return [], n


# ---------------------------------------------------------------------------
# 检查项
# ---------------------------------------------------------------------------

def check_resource_references() -> int:
    print("=" * 76)
    print("[1/7] 资源引用完整性 (res:// references)")
    print("=" * 76)
    if not GAME_DIR.is_dir():
        print(f"  [ERROR] 缺少 game 目录: {GAME_DIR}")
        print()
        return 1

    gd_files = iter_project_files(GAME_DIR / "scripts", (".gd",))
    tscn_files = iter_project_files(GAME_DIR / "scenes", (".tscn",))
    all_files = gd_files + tscn_files

    errors: List[str] = []
    verified_refs = set()
    checked_count = 0
    skipped_dynamic = 0
    skipped_prefix = 0

    for path in all_files:
        text = path.read_text(encoding="utf-8", errors="replace")
        literals = extract_gd_strings(text) if path.suffix == ".gd" else extract_tscn_strings(text)
        is_gd = path.suffix == ".gd"

        for lit in literals:
            # 跳过字符串字面量后紧跟 %（格式化）或 +（拼接）的动态路径表达式
            tail = text[lit.end_pos:lit.end_pos + 24]
            nl_idx = tail.find("\n")
            tail_line = tail[:nl_idx] if nl_idx != -1 else tail
            tail_stripped = tail_line.lstrip()
            followed_by_op = tail_stripped.startswith("+") or tail_stripped.startswith("%")

            for m in RES_REF_RE.finditer(lit.raw):
                ref = m.group(0)
                # 仅处理出现在字面量起始处的路径（排除路径后跟 %s 已在下方拦截的情况）
                if ref == "res://":
                    skipped_prefix += 1
                    continue
                if "%" in ref or (m.end() == len(lit.raw.strip()) and followed_by_op):
                    skipped_dynamic += 1
                    continue
                # 对 .gd 再确认路径字符串后面没有紧跟字符串内部的非路径描述字符
                if is_gd and ref != lit.raw.strip() and lit.raw.strip().startswith("res://"):
                    # 字面量以 res:// 开头但整体被 RES_REF_RE 截断（如含空格），按动态跳过
                    skipped_dynamic += 1
                    continue

                checked_count += 1
                rel_under_game = ref[len("res://"):]
                target_fs = os.path.normpath(os.path.join(str(GAME_DIR), rel_under_game))
                if os.path.exists(target_fs):
                    verified_refs.add(ref)
                else:
                    line_no = text.count("\n", 0, lit.content_start + m.start()) + 1
                    target_display = os.path.relpath(target_fs, str(PROJECT_ROOT))
                    errors.append(
                        f"  [ERROR] {rel_posix(path)}:{line_no} 引用不存在: {ref} (解析为 {target_display})"
                    )

    status = "OK" if not errors else "ERROR"
    print(f"  [{status}] 扫描 {len(gd_files)} 个 .gd + {len(tscn_files)} 个 .tscn；"
          f"静态检查 {checked_count} 处（唯一 {len(verified_refs)} 个），"
          f"跳过动态拼接 {skipped_dynamic} 处、裸 res:// 前缀 {skipped_prefix} 处。")
    for ref in sorted(verified_refs):
        print(f"         OK  {ref}")
    for line in errors:
        print(line)
    print()
    return len(errors)


def check_shader_smoothstep() -> int:
    print("=" * 76)
    print("[2/7] RTX 5060 Vulkan 着色器红线 (smoothstep edge0 > edge1)")
    print("=" * 76)
    gd_files = iter_project_files(GAME_DIR, (".gd",))
    shader_files = (
        iter_project_files(GAME_DIR / "addons", (".gdshader",))
        + iter_project_files(GAME_DIR / "assets/vfx_shaders", (".gdshader",))
    )

    errors: List[str] = []
    shader_block_count = 0
    smoothstep_calls = 0
    literal_bounds_calls = 0

    for path in gd_files + shader_files:
        text = path.read_text(encoding="utf-8", errors="replace")
        if path.suffix == ".gdshader":
            blocks = [(0, text)]
        else:
            blocks = [
                (lit.content_start, lit.raw) for lit in extract_gd_strings(text)
                if "shader_type" in lit.raw or (lit.is_multiline and GLSL_HINT_RE.search(lit.raw))
            ]
            shader_block_count += len(blocks)
        for offset, code in blocks:
            clean_code = mask_glsl_comments(code)

            for m in SMOOTHSTEP_RE.finditer(clean_code):
                smoothstep_calls += 1
                open_paren_idx = m.end() - 1
                args, _close_idx = split_smoothstep_args(clean_code, open_paren_idx)
                if len(args) < 2:
                    continue
                a_str, b_str = args[0], args[1]
                if not (NUM_LITERAL_RE.fullmatch(a_str) and NUM_LITERAL_RE.fullmatch(b_str)):
                    continue
                literal_bounds_calls += 1
                a_val = float(a_str)
                b_val = float(b_str)
                if a_val > b_val:
                    start = offset + m.start()
                    line_no = text.count("\n", 0, start) + 1
                    line_end = text.find("\n", start)
                    src_line = text[start: line_end if line_end != -1 else len(text)].strip()
                    errors.append(
                        f"  [ERROR] {rel_posix(path)}:{line_no} smoothstep 边界反序: "
                        f"a={a_str} ({a_val:g}) > b={b_str} ({b_val:g}) | {src_line[:90]}"
                    )

    status = "OK" if not errors else "ERROR"
    print(f"  [{status}] 扫描 {len(gd_files)} 个 .gd 和 {len(shader_files)} 个 .gdshader，"
          f"识别内嵌着色器/片段 {shader_block_count} 块；"
          f"共 {smoothstep_calls} 处 smoothstep（其中 {literal_bounds_calls} 处边界均为数字字面量），"
          f"反序 {len(errors)} 处。")
    for line in errors:
        print(line)
    print()
    return len(errors)


def check_license_files() -> int:
    print("=" * 76)
    print("[3/7] 关键开源署名文件完好 (LICENSE / ATTRIBUTION)")
    print("=" * 76)
    errors: List[str] = []
    for rel in REQUIRED_LICENSE_FILES:
        path = PROJECT_ROOT / rel
        if not path.is_file():
            errors.append(f"  [ERROR] 文件缺失: {rel}")
            continue
        size = path.stat().st_size
        content = path.read_text(encoding="utf-8", errors="replace")
        if size == 0 or not content.strip():
            errors.append(f"  [ERROR] 文件为空: {rel} (size={size} bytes)")
        else:
            print(f"         OK  {rel} ({size:,} bytes, {len(content.splitlines())} 行)")

    status = "OK" if not errors else "ERROR"
    print(f"  [{status}] 关键署名文件检查：{len(REQUIRED_LICENSE_FILES) - len(errors)}/{len(REQUIRED_LICENSE_FILES)} 完好。")
    for line in errors:
        print(line)
    print()
    return len(errors)


def check_asset_manifest() -> int:
    print("=" * 76)
    print("[4/7] 资产与插件清单 (Asset Manifest — 信息统计，不计 ERROR)")
    print("=" * 76)
    for label, rel_dir, pattern in ASSET_MANIFEST_SPECS:
        directory = PROJECT_ROOT / rel_dir
        files = sorted(directory.glob(pattern), key=lambda p: p.name.lower()) if directory.is_dir() else []
        total_bytes = sum(f.stat().st_size for f in files if f.is_file())
        total_mb = total_bytes / (1024 * 1024)
        dir_note = "" if directory.is_dir() else "  [WARN: 目录不存在]"
        print(f"  {label} ({rel_dir}/{pattern}): {len(files)} 个, 总大小 {total_mb:.2f} MB ({total_bytes:,} bytes){dir_note}")
        for f in files:
            f_mb = f.stat().st_size / (1024 * 1024)
            if f_mb >= 1.0:
                print(f"         - {f.name:<32} {f_mb:7.2f} MB")
            else:
                print(f"         - {f.name:<32} {f.stat().st_size / 1024:7.1f} KB")
    addons = GAME_DIR / "addons"
    plugins = sorted(p.name for p in addons.glob("*") if p.is_dir() and not p.name.startswith("."))
    dir_note = "" if addons.is_dir() else "  [WARN: 目录不存在]"
    print(f"  插件 (game/addons/): {len(plugins)} 个{dir_note}")
    for name in plugins:
        print(f"         - {name}")
    print()
    return 0


def check_code_hygiene() -> int:
    print("=" * 76)
    print("[5/7] 代码 Hygiene (冲突标记 & 空 .gd 文件)")
    print("=" * 76)
    gd_files = iter_project_files(GAME_DIR, (".gd",))
    tscn_files = iter_project_files(GAME_DIR, (".tscn",))
    hygiene_files = gd_files + tscn_files
    project_godot = GAME_DIR / "project.godot"
    if project_godot.is_file():
        hygiene_files.append(project_godot)

    errors: List[str] = []
    for path in hygiene_files:
        text = path.read_text(encoding="utf-8", errors="replace")
        for line_no, line in enumerate(text.splitlines(), 1):
            for marker in ("<<<<<<<", ">>>>>>>"):
                if marker in line:
                    errors.append(
                        f"  [ERROR] 冲突标记 {marker} -> {rel_posix(path)}:{line_no}: {line.strip()[:90]}"
                    )

    empty_gd_count = 0
    for path in gd_files:
        text = path.read_text(encoding="utf-8", errors="replace")
        if path.stat().st_size == 0 or not text.strip():
            empty_gd_count += 1
            errors.append(f"  [ERROR] 空 .gd 文件 -> {rel_posix(path)} ({path.stat().st_size} bytes)")

    status = "OK" if not errors else "ERROR"
    print(f"  [{status}] 检查 {len(hygiene_files)} 个文本文件冲突标记；扫描 {len(gd_files)} 个 .gd 非空（空文件 {empty_gd_count} 个）。")
    for line in errors:
        print(line)
    print()
    return len(errors)


def check_stage_and_ai() -> int:
    print("=" * 76)
    print("[6/7] v0.15.x 关键模块与工具、舞台、BGM、镜影 AI、历史战绩与 UI 回归场景")
    print("=" * 76)
    errors = 0
    scripts = GAME_DIR / "scripts"
    for rel in (
        "game/scripts/combat/CombatFeelConfig.gd",
        "game/scripts/combat/VfxLibrary.gd",
        "game/scripts/combat/Cc0AnimLoader.gd",
        "tools/prune_github_releases.py",
        "tools/retarget_cc0_anims.py",
    ):
        if not (PROJECT_ROOT / rel).is_file():
            print(f"  [ERROR] 缺少关键模块或工具: {rel}")
            errors += 1
        else:
            print(f"         OK  {rel}")

    checks = {
        "arena/StageCatalog.gd": (
            (r'\bSTAGE_ORDER\b[^\n]*\[[^\]]*"frost_citadel"', "舞台顺序"),
            (r'\bSTAGE_ORDER\b[^\n]*\[[^\]]*"bamboo_valley"', "青竹林谷舞台顺序"),
            (r'"frost_citadel"\s*:\s*return\s+_frost_citadel\(\)', "舞台配置分派"),
            (r'"bamboo_valley"\s*:\s*return\s+_bamboo_valley\(\)', "青竹林谷舞台配置分派"),
        ),
        "autoload/MatchHistory.gd": (
            (r'(?m)^const\s+PATH\s*:?=\s*"user://match_history\.json"', "战绩存档路径"),
            (r'(?m)^const\s+LIMIT\s*:?=\s*20\b', "最近 20 场"),
            (r'(?m)^static\s+func\s+record_match\s*\(', "record_match"),
            (r'(?m)^static\s+func\s+load_entries\s*\(', "load_entries"),
            (r'(?m)^static\s+func\s+get_career_summary\s*\(', "get_career_summary"),
            (r'(?m)^static\s+func\s+clear_history\s*\(', "clear_history"),
        ),
        "autoload/GameState.gd": (
            (r'(?m)^func\s+set_best_of\s*\(', "set_best_of"),
            (r'\bget_stage_order\(\)[^\n]*\s+return\s+(?:StageCatalog\.get_all_ids\(\)|\[[^\]]*"frost_citadel")', "选场顺序"),
            (r'\bget_stage_order\(\)[^\n]*\s+return\s+(?:StageCatalog\.get_all_ids\(\)|\[[^\]]*"bamboo_valley")', "青竹林谷选场顺序"),
        ),
        "autoload/state/CharacterCatalog.gd": (
            (r'"frost_citadel"\s*:\s*\{[^}]*"id"\s*:\s*"frost_citadel"', "舞台注册"),
            (r'"bamboo_valley"\s*:\s*\{[^}]*"id"\s*:\s*"bamboo_valley"', "青竹林谷舞台注册"),
        ),
        "arena/ArenaBuilder.gd": (
            (r'"frost_citadel"\s*:\s*return\s+3\b', "舞台模式 3"),
            (r'"bamboo_valley"\s*:\s*return\s+4\b', "青竹林谷舞台模式 4"),
            (r'\bSTAGE_FLOOR_SHADER\b', "外置地板着色器 STAGE_FLOOR_SHADER"),
        ),
        "../shaders/stage_floor.gdshader": (
            (r'\bu_stage_mode\s*==\s*3\b', "着色器 u_stage_mode == 3"),
            (r'\bu_stage_mode\s*==\s*4\b', "着色器 u_stage_mode == 4"),
        ),
        "ai/PlayerHabitTracker.gd": (
            (r'(?m)^static\s+func\s+get_summary_text\s*\(', "get_summary_text"),
        ),
        "ui/HUD.gd": (
            (r'(?m)^func\s+set_round_score\s*\(', "set_round_score"),
            (r'(?m)^func\s+set_training_visible\s*\(', "set_training_visible"),
        ),
        "ui/MobileTouchControls.gd": (
            (r'(?m)^class_name\s+MobileTouchControls\b', "class_name MobileTouchControls"),
            (r'(?m)^func\s+reset_touches\s*\(', "reset_touches"),
        ),
        "ai/FighterAI.gd": (
            (r'\b(?:preload|load)\(\s*"res://scripts/ai/PlayerHabitTracker\.gd"\s*\)', "镜影统计引用"),
        ),
    }
    for rel, rules in checks.items():
        path = scripts / rel
        if not path.is_file():
            print(f"  [ERROR] 缺少脚本: {rel}")
            errors += 1
            continue
        source = path.read_text(encoding="utf-8", errors="replace")
        code = re.sub(r"#[^\n]*", "", source)
        if path.name == "ArenaBuilder.gd":
            code = mask_glsl_comments(code)
        before = errors
        for pattern, label in rules:
            if not re.search(pattern, code):
                print(f"  [ERROR] {rel} 缺少 {label}")
                errors += 1
        if errors == before:
            print(f"         OK  {rel}")

    for track in ("menu", "star_temple", "sky_islands", "cyber_tower", "frost_citadel", "bamboo_valley"):
        wav = GAME_DIR / "assets/audio" / f"bgm_{track}.wav"
        if not wav.is_file() or wav.stat().st_size <= 44:
            print(f"  [ERROR] BGM 缺失或无音频数据: {wav.name}")
            errors += 1
        else:
            print(f"         OK  {wav.name}")

    for qa_name in ("scenes/UiSystemsQA.tscn", "scenes/DomainModesQA.tscn", "scenes/MobileAndHudQA.tscn", "scenes/ResponsiveLayoutQA.tscn"):
        scene = GAME_DIR / qa_name
        if not scene.exists():
            print(f"  [SKIP] {qa_name} 尚未加入工程")
        elif not scene.is_file() or not scene.read_text(encoding="utf-8").lstrip().startswith("[gd_scene"):
            print(f"  [ERROR] {qa_name} 不是有效的 Godot 场景文件")
            errors += 1
        else:
            print(f"         OK  {qa_name}")

    props_path = GAME_DIR / "scripts/arena/StageProps.gd"
    if props_path.is_file():
        props_text = props_path.read_text(encoding="utf-8")
        if re.search(r"^\s*collision_mask\s*=\s*1\s*$", props_text, flags=re.MULTILINE):
            print("  [ERROR] StageProps.gd 存在 collision_mask = 1（角色在 layer 2，会导致晶石/风柱无法触发！）")
            errors += 1
        elif props_text.count("collision_mask = 3") < 2:
            print("  [ERROR] StageProps.gd 中 UpdraftPad / EnergyPickup 缺少 collision_mask = 3")
            errors += 1
        else:
            print("         OK  StageProps.gd Area3D collision_mask = 3（覆盖角色 layer 2）")

    # 校验 README.md 版本号与 GameState.APP_VERSION 同步，杜绝文档落后发版
    gs_path = GAME_DIR / "scripts/autoload/GameState.gd"
    readme_path = PROJECT_ROOT / "README.md"
    if gs_path.is_file() and readme_path.is_file():
        m_ver = re.search(r'const\s+APP_VERSION\s*:\s*String\s*=\s*"([^"]+)"', gs_path.read_text(encoding="utf-8"))
        if m_ver:
            ver = m_ver.group(1)
            if ver not in readme_path.read_text(encoding="utf-8"):
                print(f"  [ERROR] README.md 未包含当前版本号 {ver}（与 GameState.APP_VERSION 脱节）")
                errors += 1
            else:
                print(f"         OK  README.md 版本号与 GameState.APP_VERSION ({ver}) 同步")
    print()
    return errors


def check_gd_line_limits() -> int:
    print("=" * 76)
    print("[7/7] GDScript 行数棘轮门禁 (Anti-Monolith Ratchet Gate)")
    print("=" * 76)
    config_path = PROJECT_ROOT / "tools" / "gd_line_limits.json"
    if not config_path.is_file():
        print(f"  [ERROR] 缺少棘轮配置文件: {rel_posix(config_path)}")
        print()
        return 1

    try:
        config = json.loads(config_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"  [ERROR] 无法解析 {rel_posix(config_path)}: {exc}")
        print()
        return 1

    default_prod_limit = int(config.get("default_prod_limit", 450))
    default_qa_limit = int(config.get("default_qa_limit", 600))
    shrink_hint_threshold = int(config.get("shrink_hint_threshold", 50))
    raw_caps = config.get("ratchet_caps", {})
    if not isinstance(raw_caps, dict):
        print(f"  [ERROR] {rel_posix(config_path)} 中 ratchet_caps 必须为 JSON 对象")
        print()
        return 1

    ratchet_caps = {str(k).replace("\\", "/"): int(v) for k, v in raw_caps.items()}
    gd_files = iter_project_files(GAME_DIR / "scripts", (".gd",))

    errors: List[str] = []
    infos: List[str] = []
    seen_paths = set()
    hint = "请按模块化规矩拆分子模块，禁止继续往大文件堆砌"

    for path in gd_files:
        rel = rel_posix(path)
        seen_paths.add(rel)
        line_count = len(path.read_text(encoding="utf-8", errors="replace").splitlines())
        is_qa = rel.startswith("game/scripts/qa/")
        default_limit = default_qa_limit if is_qa else default_prod_limit

        if rel in ratchet_caps:
            cap = ratchet_caps[rel]
            if line_count > cap:
                errors.append(
                    f"  [ERROR] {rel} 当前 {line_count} 行 > 棘轮上限 {cap} 行（+{line_count - cap}）—— {hint}"
                )
            elif cap - line_count >= shrink_hint_threshold:
                infos.append(
                    f"  [INFO] {rel} 当前 {line_count} 行（较上限 {cap} 减少 {cap - line_count} 行）—— 可下调上限以锁住瘦身成果"
                )
        elif line_count > default_limit:
            kind_label = "QA " if is_qa else "生产"
            errors.append(
                f"  [ERROR] {rel} 当前 {line_count} 行 > 默认{kind_label}上限 {default_limit} 行（+{line_count - default_limit}）—— {hint}"
            )

    for rel in sorted(ratchet_caps):
        if rel not in seen_paths:
            infos.append(f"  [INFO] {rel} 已不存在，可从 tools/gd_line_limits.json 移除过期棘轮条目")

    if not errors:
        print(
            f"  [OK] GDScript 行数棘轮门禁（扫描 {len(gd_files)} 个 .gd，{len(ratchet_caps)} 个文件受控，0 越线；"
            f"默认上限：生产 {default_prod_limit} / QA {default_qa_limit} 行）"
        )
    else:
        print(
            f"  [ERROR] GDScript 行数棘轮门禁（扫描 {len(gd_files)} 个 .gd，{len(ratchet_caps)} 个文件受控，{len(errors)} 越线）"
        )
    for line in errors:
        print(line)
    for line in infos:
        print(line)
    print()
    return len(errors)


def main() -> int:
    print("########################################################################")
    print("# Project Health Check — 静态体检与 RTX 5060 着色器红线")
    print(f"# 工程根目录: {PROJECT_ROOT}")
    print("########################################################################")

    total_errors = 0
    total_errors += check_resource_references()
    total_errors += check_shader_smoothstep()
    total_errors += check_license_files()
    total_errors += check_asset_manifest()
    total_errors += check_code_hygiene()
    total_errors += check_stage_and_ai()
    total_errors += check_gd_line_limits()

    print("=" * 76)
    if total_errors > 0:
        print(f"FINAL RESULT: FAIL — 共检出 {total_errors} 个 ERROR（退出码 1）")
        print("=" * 76)
        return 1
    print("FINAL RESULT: ALL GREEN — 0 ERROR，全部检查通过（退出码 0）")
    print("=" * 76)
    return 0


if __name__ == "__main__":
    sys.exit(main())
