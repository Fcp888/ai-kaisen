"""为 whale_adult 骨架重定向已确认的 8 条 CC0 动作。

blender.exe -b --factory-startup --python-exit-code 1 -P tools/retarget_cc0_anims.py -- --dry-run
去掉 --dry-run 后才会在 game/assets/animations_cc0/ 新建 8 个 GLB 和 mapping.json。
直接在 glTF 的 Y-up 世界坐标中运算，使用 Blender 4.5 自带的 NumPy。
不导入场景或网格，避免 Blender 改写骨轴、绑定矩阵、动作名称或采样率。
"""

import argparse
import json
from pathlib import Path
import struct
import sys

import numpy as np


PROJECT = Path(__file__).resolve().parents[1]
SOURCE = Path(r"D:\antigravity spacework\ai乱斗资源库\动作")
TARGET = PROJECT / "game/assets/models/whale_adult.glb"
OUTPUT = PROJECT / "game/assets/animations_cc0"
UAL = Path("01_Quaternius_UAL通用46动作_CC0/AnimationLibrary_Godot_Standard.gltf")
SINGLE = Path("02_已选闪避起跳与开领域GLB_CC0")
CLIPS = {
    UAL: ("Spell_Simple_Enter", "Spell_Simple_Shoot", "Sword_Attack", "Jump_Start", "Jump_Land"),
    SINGLE / "kay-dodge-forward.glb": ("kay-dodge-forward",),
    SINGLE / "kay-ranged-magic-raise.glb": ("kay-ranged-magic-raise",),
    SINGLE / "ual-ninja-jump-start.glb": ("ual-ninja-jump-start",),
}
CREDITS = {
    "Quaternius": "https://quaternius.com/packs/universalanimationlibrary.html",
    "Kay Lousberg": "https://kaylousberg.itch.io/kaykit-character-animations",
}

# 首选项目骨名。UAL / UE 的中间脊柱和 KayKit 的 wrist 仍参与世界姿态计算。
ALIASES = {
    "root": (), "pelvis": ("hips",), "spine": ("spine.002", "spine_02", "spine.001", "spine_01"),
    "chest": ("spine.003", "spine_03"), "neck": ("neck_01",), "head": (),
}
for side in ("L", "R"):
    for bone, aliases in {
        "clavicle": ("shoulder",), "upper_arm": ("upperarm",),
        "forearm": ("lowerarm",), "hand": (), "thigh": ("upperleg",),
        "shin": ("lowerleg", "calf"), "foot": (),
    }.items():
        ALIASES[f"{bone}.{side}"] = tuple(
            stem + sep + side for stem in (bone, *aliases) for sep in (".", "_")
        )


def unit(v):
    norm = np.linalg.norm(v, axis=-1, keepdims=True)
    if not np.isfinite(norm).all() or np.any(norm < 1e-10):
        raise ValueError("无效的方向或四元数")
    return v / norm


# glTF 四元数顺序为 xyzw，首维可同时容纳整条动作的所有帧。
IDENTITY = np.array([0., 0., 0., 1.])


def inverse(q):
    return q * [-1, -1, -1, 1]


def mul(a, b):
    u, v = a[..., :3], b[..., :3]
    xyz = a[..., 3:] * v + b[..., 3:] * u + np.cross(u, v)
    w = a[..., 3:] * b[..., 3:] - (u * v).sum(axis=-1, keepdims=True)
    return unit(np.concatenate((xyz, w), axis=-1))


def rotate(q, v):
    xyz = q[..., :3]
    return v + 2 * np.cross(xyz, np.cross(xyz, v) + q[..., 3:] * v)


def sample(times, values, frames, mode, is_rotation):
    """按原始时间戳的并集取样，兼容常量轨、阶跃和最短弧球面插值。"""
    if len(times) != len(values) or np.any(np.diff(times) <= 0) or mode not in ("STEP", "LINEAR"):
        raise ValueError(f"不支持的采样轨道或时间顺序：{mode}")
    lo = (np.searchsorted(times, frames, side="right") - 1).clip(0, len(times) - 1)
    if mode == "STEP" or len(times) == 1:
        return values[lo]
    hi = np.minimum(lo + 1, len(times) - 1)
    t = ((frames - times[lo]) / np.maximum(times[hi] - times[lo], 1e-12)).clip(0, 1)[:, None]
    a, b = values[lo], values[hi]
    if not is_rotation:
        return a + t * (b - a)
    dot = (a * b).sum(axis=-1, keepdims=True)
    b = np.where(dot < 0, -b, b)
    angle = np.arccos(np.abs(dot).clip(0., 1.))
    # 归一化会消去共同的 sin(angle) 分母。角度很小时用线性插值。
    return unit(np.where(angle < 1e-6, a + t * (b - a),
                         np.sin((1 - t) * angle) * a + np.sin(t * angle) * b))


def read_asset(path):
    if path.suffix == ".gltf":
        doc = json.loads(path.read_bytes())
        if doc["buffers"][0]["uri"] != path.with_suffix(".bin").name:
            raise ValueError(f"UAL 外部缓冲区与文件名不符：{path}")
        return doc, path.with_suffix(".bin").read_bytes()
    data = path.read_bytes()
    magic, version, total, size, kind = struct.unpack_from("<4sIII4s", data)
    if (magic, version, total, kind) != (b"glTF", 2, len(data), b"JSON"):
        raise ValueError(f"无效 GLB：{path}")
    length, kind = struct.unpack_from("<I4s", data, 20 + size)
    if kind != b"BIN\0" or len(data) != 28 + size + length:
        raise ValueError(f"无效 GLB 二进制数据：{path}")
    return json.loads(data[20:20 + size]), memoryview(data)[28 + size:]


class Rig:
    """这批素材均为单皮肤、单位缩放、TRS 骨架。遇到其他布局时停止。"""

    def __init__(self, path):
        self.doc, self.data = read_asset(path)
        self.skin, = self.doc["skins"]
        nodes = self.doc["nodes"]
        self.names = {i: nodes[i]["name"] for i in self.skin["joints"]}
        self.index = {name: i for i, name in self.names.items()}
        if len(self.index) != len(self.names):
            raise ValueError(f"骨名重复：{path}")
        parents = {child: i for i, n in enumerate(nodes) for child in n.get("children", [])}
        self.parent = {name: self.names.get(parents.get(i)) for i, name in self.names.items()}
        root, = (n for n, p in self.parent.items() if p is None)
        self.container = nodes[parents[self.index[root]]]
        if root != "root" or parents[self.index[root]] in parents or any(
            key in self.container for key in ("matrix", "translation", "rotation", "scale")
        ):
            raise ValueError(f"预期 root 上层是无变换的骨架节点：{path}")
        self.order = [root]
        for name in self.order:
            self.order.extend(n for n, p in self.parent.items() if p == name)
        if len(self.order) != len(self.names):
            raise ValueError(f"骨架层级不连通：{path}")
        self.rotation, self.position = {}, {}
        for i, name in self.names.items():
            node = nodes[i]
            if "matrix" in node or not np.allclose(node.get("scale", 1), 1, atol=1e-5):
                raise ValueError(f"不支持的骨骼变换：{name}")
            self.rotation[name] = unit(np.asarray(node.get("rotation", IDENTITY), dtype=float))
            self.position[name] = np.asarray(node.get("translation", [0, 0, 0]), dtype=float)
        self.rest = self.world(self.rotation)
        self.points = {None: np.zeros(3)}
        for n in self.order:
            p = self.parent[n]
            self.points[n] = self.points[p] + rotate(self.rest[p], self.position[n])

    def accessor(self, i):
        a = self.doc["accessors"][i]
        view = self.doc["bufferViews"][a["bufferView"]]
        if a["componentType"] != 5126 or "sparse" in a or view["buffer"] != 0:
            raise ValueError(f"不支持的动作或绑定数据格式：{i}")
        width = {"VEC3": 3, "VEC4": 4, "SCALAR": 1, "MAT4": 16}[a["type"]]
        offset = view.get("byteOffset", 0) + a.get("byteOffset", 0)
        stride = view.get("byteStride", width * 4)
        result = np.ndarray((a["count"], width), "<f4", self.data, offset, (stride, 4))
        if not np.isfinite(result).all():
            raise ValueError(f"数据含有非有限数值：{i}")
        return result.astype(float)

    def world(self, local):
        world = {None: IDENTITY}
        for n in self.order:
            world[n] = mul(world[self.parent[n]], local[n])
        return world

    def animation(self, name):
        matches = [a for a in self.doc["animations"] if a.get("name") == name]
        if len(matches) != 1:
            raise ValueError(f"必须精确匹配一条动作：{name}")
        anim = matches[0]
        times = {i: self.accessor(i).ravel() for i in {s["input"] for s in anim["samplers"]}}
        frames = np.unique(np.concatenate(list(times.values())))
        if len(frames) < 2 or frames[0] != 0:
            raise ValueError(f"动作时间范围异常：{name}")
        local, pos = self.rotation.copy(), self.position.copy()
        for channel in anim["channels"]:
            dst = channel["target"]
            n, prop = self.names[dst["node"]], dst["path"]
            s = anim["samplers"][channel["sampler"]]
            data = self.accessor(s["output"])
            if prop == "scale" and np.allclose(data, 1., atol=1e-4):
                continue
            if prop not in ("rotation", "translation"):
                raise ValueError(f"未支持的轨道：{name} / {n} / {prop}")
            if prop == "translation" and n not in ("root", "pelvis", "hips", "DEF-hips"):
                continue  # 保持目标四肢骨长
            values = sample(times[s["input"]], data, frames, s.get("interpolation", "LINEAR"),
                            prop == "rotation")
            if prop == "rotation":
                local[n] = unit(values)
            else:
                pos[n] = values
        return frames, self.world(local), pos


def bone_map(src, dst):
    names = {n.lower().removeprefix("def-"): n for n in src.order}
    mapping = {}
    for name, aliases in ALIASES.items():
        if name not in dst.index:
            raise ValueError(f"参考模型缺少核心骨：{name}")
        for key in (name, *aliases):
            if key.lower() in names:
                mapping[name] = names[key.lower()]
                break
    missing = set(ALIASES) - mapping.keys() - {"neck", "clavicle.L", "clavicle.R"}
    if missing or len(set(mapping.values())) != len(mapping):
        raise ValueError(f"核心骨映射缺失或重复：{sorted(missing)}")
    return mapping


def arm_offsets(src, dst, mapping):
    # 将目标 A 姿手臂校准到源 T 姿。用实际关节连线，避免不同骨轴和 roll 的影响。
    offsets = {}
    for side in ("L", "R"):
        arm, fore, hand = (f"{n}.{side}" for n in ("upper_arm", "forearm", "hand"))
        for start, end in ((arm, fore), (fore, hand)):
            a = unit(dst.points[end] - dst.points[start])
            b = unit(src.points[mapping[end]] - src.points[mapping[start]])
            offsets[start] = unit(np.r_[np.cross(a, b), 1 + np.dot(a, b)])
        offsets[hand] = offsets[fore]
    return offsets


def retarget(src, dst, mapping, clip):
    times, pose, pos = src.animation(clip)
    offsets = arm_offsets(src, dst, mapping)
    scale = ((dst.points["head"] - dst.points["root"])[1] /
             (src.points[mapping["head"]] - src.points[mapping["root"]])[1])
    if not 0 < scale < float("inf"):
        raise ValueError("骨架身高比例异常")
    world, tracks = {None: IDENTITY}, {}
    for n in dst.order:
        parent = world[dst.parent[n]]
        if n not in mapping:
            world[n] = mul(parent, dst.rotation[n])
            continue
        s = mapping[n]
        delta = mul(pose[s], inverse(src.rest[s]))
        world[n] = mul(delta, mul(offsets.get(n, IDENTITY), dst.rest[n]))
        local = mul(inverse(parent), world[n])
        q = np.broadcast_to(local, (len(times), 4)).copy()
        # q 和 -q 是同一姿态。保持相邻四元数同半球，避免回放时绕长弧。
        flip = (q[1:] * q[:-1]).sum(axis=1) < 0
        q[1:] *= np.cumprod(np.where(flip, -1., 1.))[:, None]
        tracks[n, "rotation"] = q
        if n in ("root", "pelvis"):
            move = rotate(pose[src.parent[s]], pos[s] - src.position[s])
            local_pos = dst.position[n] + rotate(inverse(parent), move) * scale
            tracks[n, "translation"] = np.broadcast_to(local_pos, (len(times), 3))
    return times, tracks, float(scale)


def make_glb(dst, clip, times, tracks):
    """仅复制目标关节的静态 TRS 与逆绑定矩阵，重建索引；不复制任何原模型资源。"""
    binary, views, accessors = bytearray(), [], []

    def add(array, kind):
        values = np.asarray(array, dtype="<f4")
        if not np.isfinite(values).all():
            raise ValueError(f"{clip} 产生了非有限数值")
        views.append({"buffer": 0, "byteOffset": len(binary), "byteLength": values.nbytes})
        binary.extend(values.tobytes())
        a = {"bufferView": len(views) - 1, "componentType": 5126, "count": len(values), "type": kind}
        if kind == "SCALAR":
            a.update(min=[float(values.min())], max=[float(values.max())])
        accessors.append(a)
        return len(accessors) - 1

    # 逆绑定矩阵按原 skin.joints 排列，独立于节点遍历顺序。
    ids = {name: i for i, name in enumerate(dst.names.values())}
    nodes = []
    for i in dst.names:
        original = dst.doc["nodes"][i]
        node = {k: original[k] for k in ("name", "translation", "rotation", "scale") if k in original}
        children = [ids[dst.names[c]] for c in original.get("children", ()) if c in dst.names]
        if children:
            node["children"] = children
        nodes.append(node)
    nodes.append({"name": dst.container["name"], "children": [ids["root"]]})
    skin = {"name": dst.skin["name"], "joints": list(ids.values()), "skeleton": ids["root"],
            "inverseBindMatrices": add(dst.accessor(dst.skin["inverseBindMatrices"]), "MAT4")}
    timeline = add(times, "SCALAR")
    samplers, channels = [], []
    for (name, prop), values in tracks.items():
        output = add(values, "VEC4" if prop == "rotation" else "VEC3")
        channels.append({"sampler": len(samplers), "target": {"node": ids[name], "path": prop}})
        samplers.append({"input": timeline, "output": output, "interpolation": "LINEAR"})
    doc = {
        "asset": {"version": "2.0", "generator": "ai-kaisen / retarget_cc0_anims.py"},
        "scene": 0, "scenes": [{"nodes": [len(nodes) - 1]}], "nodes": nodes, "skins": [skin],
        "animations": [{"name": clip, "samplers": samplers, "channels": channels}],
        "buffers": [{"byteLength": len(binary)}], "bufferViews": views, "accessors": accessors,
    }
    header = json.dumps(doc, separators=(",", ":"), allow_nan=False).encode("utf-8")
    header += b" " * (-len(header) % 4)
    total = 28 + len(header) + len(binary)  # 所有 accessor 均为 float32，BIN 已对齐。
    return (struct.pack("<4sIII4s", b"glTF", 2, total, len(header), b"JSON") + header
            + struct.pack("<I4s", len(binary), b"BIN\0") + binary)


def build(source):
    dst = Rig(TARGET)
    report = {
        "target": TARGET.relative_to(PROJECT).as_posix(),
        "target_joints": dst.order,
        "method": "world quaternion delta; T-pose arm alignment; scaled root/pelvis motion",
        "animation_license": "CC0-1.0", "credits": CREDITS, "sources": [],
    }
    outputs = {}
    for path, clips in CLIPS.items():
        src = Rig(source / path)
        mapping = bone_map(src, dst)
        entry = {
            "source": path.as_posix(),
            "author": "Kay Lousberg" if path.name.startswith("kay-") else "Quaternius",
            "target_to_source": mapping,
            "inherit_parent": [n for n in dst.order if n not in mapping],
            "clips": [],
        }
        for name in clips:
            times, tracks, scale = retarget(src, dst, mapping, name)
            filename = name + ".glb"
            outputs[filename] = make_glb(dst, name, times, tracks)
            entry["clips"].append({
                "name": name, "output": filename, "samples": len(times),
                "duration_seconds": float(times[-1]), "tracks": len(tracks),
                "translation_scale": scale,
            })
            print(f"{name}: {len(mapping)}/{len(ALIASES)} 核心骨，{len(times)} 帧，{times[-1]:.4f} s")
        report["sources"].append(entry)
    outputs["mapping.json"] = json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False).encode()
    return outputs


def write_outputs(outputs):
    # 固定独立目录，拒绝指向其他路径的目录联接、已有文件及符号链接。
    if OUTPUT.resolve() != OUTPUT:
        raise ValueError(f"输出路径存在重定向：{OUTPUT}")
    for filename in outputs:
        path = OUTPUT / filename
        if path.parent != OUTPUT or path.exists() or path.is_symlink():
            raise FileExistsError(f"拒绝覆盖或越界写入：{path}")
    OUTPUT.mkdir(exist_ok=True)
    for filename, data in outputs.items():
        with (OUTPUT / filename).open("xb") as stream:
            stream.write(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--source-dir", type=Path, default=SOURCE, help="已确认动作库根目录")
    parser.add_argument("--dry-run", action="store_true", help="仅在内存中校验映射与输出，不写文件")
    argv = sys.argv[1:]
    if "--" in argv:
        argv = argv[argv.index("--") + 1:]
    args = parser.parse_args(argv)
    outputs = build(args.source_dir)
    if args.dry_run:
        print(f"预览完成：{len(outputs) - 1} 条动作和映射报告，未写文件。")
    else:
        write_outputs(outputs)
        print(f"已新建 {len(outputs) - 1} 条动作和 mapping.json：{OUTPUT}")


if __name__ == "__main__":
    main()
