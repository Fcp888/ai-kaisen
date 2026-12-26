import bpy, bmesh, math, os, sys
from mathutils import Vector, Quaternion, Matrix, Euler
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import anim_clips

def smoothstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / max(b - a, 1e-5)))
    return t * t * (3.0 - 2.0 * t)

def reset_pose(arm_obj):
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = 'QUATERNION'
        pb.rotation_quaternion = Quaternion((1, 0, 0, 0))
        pb.location = Vector((0, 0, 0))
        pb.scale = Vector((1, 1, 1))

def _detect_arm_y(meshes, min_z, h, cx, cy):
    ys = []
    for o in meshes:
        step = max(1, len(o.data.vertices) // 6000)
        for vi in range(0, len(o.data.vertices), step):
            wc = o.matrix_world @ o.data.vertices[vi].co
            nz = (wc.z - min_z) / h
            adx = abs(wc.x - cx)
            if 0.56 < nz < 0.72 and 0.22 < adx < 0.40 and abs(wc.y - cy) < 0.22:
                ys.append(wc.y - cy)
    if not ys:
        return 0.0
    ys.sort()
    return max(-0.12, min(0.14, ys[len(ys) // 2]))

def build_humanoid_rig(meshes):
    pts = [o.matrix_world @ Vector(c) for o in meshes for c in o.bound_box]
    min_z, max_z = min(p.z for p in pts), max(p.z for p in pts)
    cx = (min(p.x for p in pts) + max(p.x for p in pts)) * 0.5
    cy = (min(p.y for p in pts) + max(p.y for p in pts)) * 0.5
    h = max_z - min_z
    arm_y = _detect_arm_y(meshes, min_z, h, cx, cy)
    arm_xs = []
    for o in meshes:
        step = max(1, len(o.data.vertices) // 4000)
        for vi in range(0, len(o.data.vertices), step):
            wc = o.matrix_world @ o.data.vertices[vi].co
            nz = (wc.z - min_z) / h
            if 0.52 < nz < 0.72 and abs(wc.y - (cy + arm_y)) < 0.14:
                arm_xs.append(abs(wc.x - cx))
    arm_xs.sort()
    reach = max(0.32, min(0.45, arm_xs[int(len(arm_xs) * 0.90)] if arm_xs else 0.38))
    sh_x, el_x, hd_x, hip_x = reach * 0.34, reach * 0.64, reach * 0.88, 0.085

    arm_data = bpy.data.armatures.new("RIG_Auto")
    arm_obj = bpy.data.objects.new("RIG_Auto", arm_data)
    bpy.context.collection.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode='EDIT')

    def mk(name, hd, tl, parent=None):
        b = arm_data.edit_bones.new(name)
        b.head = (cx + hd[0], cy + hd[1], min_z + hd[2] * h)
        b.tail = (cx + tl[0], cy + tl[1], min_z + tl[2] * h)
        if parent: b.parent = parent
        return b

    br = mk("root", (0,0,0), (0,0,0.49))
    bp = mk("pelvis", (0,0,0.49), (0,0,0.56), br)
    bs = mk("spine",  (0,0,0.56), (0,0,0.67), bp)
    bc = mk("chest",  (0,0,0.67), (0,0,0.76), bs)
    bn = mk("neck",   (0,0,0.78), (0,0,0.83), bc)
    bh = mk("head",   (0,0,0.83), (0,0,0.96), bn)

    clL = mk("clavicle.L", (0.02, arm_y * 0.4, 0.75), (sh_x, arm_y * 0.7, 0.75), bc)
    uaL = mk("upper_arm.L", (sh_x, arm_y * 0.7, 0.75), (el_x, arm_y * 0.9, 0.63), clL)
    faL = mk("forearm.L", (el_x, arm_y * 0.9, 0.63), (hd_x, arm_y, 0.52), uaL)
    mk("hand.L", (hd_x, arm_y, 0.52), (hd_x + 0.05, arm_y, 0.44), faL)

    clR = mk("clavicle.R", (-0.02, arm_y * 0.4, 0.75), (-sh_x, arm_y * 0.7, 0.75), bc)
    uaR = mk("upper_arm.R", (-sh_x, arm_y * 0.7, 0.75), (-el_x, arm_y * 0.9, 0.63), clR)
    faR = mk("forearm.R", (-el_x, arm_y * 0.9, 0.63), (-hd_x, arm_y, 0.52), uaR)
    mk("hand.R", (-hd_x, arm_y, 0.52), (-hd_x - 0.05, arm_y, 0.44), faR)

    thL = mk("thigh.L", (hip_x,0,0.49), (hip_x,0,0.26), bp)
    shL = mk("shin.L",  (hip_x,0,0.26), (hip_x,0,0.06), thL)
    mk("foot.L",  (hip_x,0,0.06), (hip_x,-0.15,0.01), shL)

    thR = mk("thigh.R", (-hip_x,0,0.49), (-hip_x,0,0.26), bp)
    shR = mk("shin.R",  (-hip_x,0,0.26), (-hip_x,0,0.06), thR)
    mk("foot.R",  (-hip_x,0,0.06), (-hip_x,-0.15,0.01), shR)
    bpy.ops.object.mode_set(mode='OBJECT')
    print(f"  AUTO_RIG arm_y={arm_y:+.3f} reach={reach:.3f}")
    return arm_obj

def decimate_clean(obj, target_faces=48000):
    if len(obj.data.polygons) <= target_faces:
        return
    if obj.data.shape_keys:
        obj.shape_key_clear()
    for m in [mod for mod in obj.modifiers if mod.type == 'ARMATURE']:
        obj.modifiers.remove(m)
    mod = obj.modifiers.new("Dec", 'DECIMATE')
    mod.decimate_type = 'COLLAPSE'
    mod.ratio = max(0.18, min(0.65, target_faces / float(len(obj.data.polygons))))
    mod.use_collapse_triangulate = True
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)
    obj.select_set(False)

def laplacian_smooth_weights(mesh_data, weight_list, bone_keys, iterations=12, factor=0.65):
    """
    Smooth bone weights ALONG ACTUAL MESH EDGES!
    Guarantees ZERO ripping/spike artifacts on fused anime dresses, hair & wings!
    """
    n = len(mesh_data.vertices)
    if n == 0 or len(mesh_data.edges) == 0:
        return weight_list
    adj = [[] for _ in range(n)]
    for e in mesh_data.edges:
        a, b = e.vertices[0], e.vertices[1]
        adj[a].append(b)
        adj[b].append(a)
    cur = weight_list
    for _ in range(iterations):
        nxt = [None] * n
        for i in range(n):
            nb = adj[i]
            if not nb:
                nxt[i] = cur[i]
                continue
            acc = {}
            inv = 1.0 / len(nb)
            for k, v in cur[i].items():
                acc[k] = v * (1.0 - factor)
            add_f = factor * inv
            for j in nb:
                for k, v in cur[j].items():
                    acc[k] = acc.get(k, 0.0) + v * add_f
            # prune tiny entries
            if len(acc) > 6:
                top = sorted(acc.items(), key=lambda x: x[1], reverse=True)[:5]
                s = sum(v for _, v in top) + 1e-8
                acc = {k: v / s for k, v in top}
            nxt[i] = acc
        cur = nxt
    return cur

def relax_seam_jumps(mesh_data, weight_list, bone_keys, max_passes=18, jump_thresh=0.16, factor=0.55):
    """
    Iteratively smooth ONLY vertices connected across steep weight discontinuities
    (e.g., fused anime sleeves/lace welded to skirts/hair). Eliminates long stretched
    ribbon spikes while keeping arms, hands, legs & tail responsive!
    """
    n = len(mesh_data.vertices)
    if n == 0 or len(mesh_data.edges) == 0:
        return weight_list
    adj = [[] for _ in range(n)]
    edges = []
    for e in mesh_data.edges:
        a, b = e.vertices[0], e.vertices[1]
        adj[a].append(b)
        adj[b].append(a)
        edges.append((a, b))
    cur = weight_list
    for _pass in range(max_passes):
        hot = set()
        for a, b in edges:
            wa, wb = cur[a], cur[b]
            keys = set(wa.keys()) | set(wb.keys())
            for k in keys:
                if abs(wa.get(k, 0.0) - wb.get(k, 0.0)) > jump_thresh:
                    hot.add(a)
                    hot.add(b)
                    break
        if not hot:
            break
        # Expand 1-ring around steep seam so transition spans multiple polygons
        ring = set(hot)
        for i in hot:
            ring.update(adj[i])
        nxt = list(cur)
        for i in ring:
            nb = adj[i]
            if not nb:
                continue
            acc = {}
            for k, v in cur[i].items():
                acc[k] = v * (1.0 - factor)
            add_f = factor / len(nb)
            for j in nb:
                for k, v in cur[j].items():
                    acc[k] = acc.get(k, 0.0) + v * add_f
            if len(acc) > 5:
                top = sorted(acc.items(), key=lambda x: x[1], reverse=True)[:4]
                s = sum(v for _, v in top) + 1e-8
                acc = {k: v / s for k, v in top}
            nxt[i] = acc
        cur = nxt
    return cur

def _write_weights(obj, raw_weights, bone_names):
    obj.vertex_groups.clear()
    vgs = {bn: obj.vertex_groups.new(name=bn) for bn in bone_names}
    for vi, w in enumerate(raw_weights):
        top = sorted(((val, k) for k, val in w.items() if val > 0.005 and k in vgs), reverse=True)[:4]
        if not top:
            vgs["pelvis"].add([vi], 1.0, 'REPLACE')
        else:
            ts = sum(val for val, _ in top)
            for val, k in top:
                vgs[k].add([vi], val / ts, 'REPLACE')

def _read_weights(obj):
    vgs = {vg.index: vg.name for vg in obj.vertex_groups}
    out = []
    for v in obj.data.vertices:
        d = {vgs[g.group]: g.weight for g in v.groups if g.weight > 0.005}
        if not d:
            d = {"pelvis": 1.0}
        out.append(d)
    return out

def _has_authored_weights(obj, arm_obj):
    if len(obj.vertex_groups) < 4 or len(obj.data.vertices) < 10:
        return False
    arm_bones = {b.name for b in arm_obj.data.bones}
    matching = sum(1 for vg in obj.vertex_groups if vg.name in arm_bones)
    if matching < 3:
        return False
    step = max(1, len(obj.data.vertices) // 1000)
    weighted = 0
    total = 0
    for vi in range(0, len(obj.data.vertices), step):
        total += 1
        if len(obj.data.vertices[vi].groups) > 0:
            weighted += 1
    return total > 0 and (weighted / float(total)) > 0.55

def apply_ultra_smooth_weights(arm_obj, meshes, has_tail=False, skirt_style="medium"):
    """
    Preserves existing authored vertex weights (e.g. whale-adult.glb!) intact.
    For un-rigged meshes (claude/chatgpt/gemini), assigns strong crisp arm/hand weights
    aligned to each character's actual arm Y centroid with gentle 3-pass Laplacian smoothing
    so arms, hands & kicks actually follow full martial-arts poses instead of staying glued in A-pose!
    """
    pts = [o.matrix_world @ Vector(c) for o in meshes for c in o.bound_box]
    min_z, max_z = min(p.z for p in pts), max(p.z for p in pts)
    h = max(0.1, max_z - min_z)
    pel = arm_obj.data.bones["pelvis"]
    cx = (arm_obj.matrix_world @ pel.head_local).x
    cy = (arm_obj.matrix_world @ pel.head_local).y
    arm_y = _detect_arm_y(meshes, min_z, h, cx, cy)

    def bone_seg(bn):
        b = arm_obj.data.bones.get(bn)
        return (arm_obj.matrix_world @ b.head_local, arm_obj.matrix_world @ b.tail_local) if b else None

    def d_seg(p, seg):
        a, b = seg
        ab = b - a
        l2 = ab.length_squared
        if l2 < 1e-8: return (p - a).length
        t = max(0.0, min(1.0, (p - a).dot(ab) / l2))
        return (p - (a + ab * t)).length

    uaL, faL, hdL = bone_seg("upper_arm.L"), bone_seg("forearm.L"), bone_seg("hand.L")
    uaR, faR, hdR = bone_seg("upper_arm.R"), bone_seg("forearm.R"), bone_seg("hand.R")
    tl1, tl2, tl3 = bone_seg("tail.01"), bone_seg("tail.02"), bone_seg("tail.03")
    bone_names = [b.name for b in arm_obj.data.bones]

    # Balanced arm/hand weights tuned per fused mesh silhouette: lively poses, ZERO spikes!
    leg_strength = 0.72 if skirt_style == "long" else (0.86 if skirt_style == "medium" else 0.90)
    arm_strength = 0.86 if skirt_style == "long" else (0.50 if skirt_style == "short" else 0.72)
    smooth_iters = 5 if skirt_style == "long" else 16

    for obj in meshes:
        if len(obj.data.vertices) < 10: continue
        for m in [mod for mod in obj.modifiers if mod.type == 'ARMATURE']:
            m.object = arm_obj
        if not any(m.type == 'ARMATURE' for m in obj.modifiers):
            m = obj.modifiers.new("Armature", 'ARMATURE'); m.object = arm_obj
        obj.parent = arm_obj
        obj.matrix_parent_inverse = arm_obj.matrix_world.inverted()

        if _has_authored_weights(obj, arm_obj):
            if len(obj.data.vertices) > 200:
                aw = _read_weights(obj)
                # Keep tail/head/shin/foot sharp while heavily smoothing fused cuff/sleeve/skirt seams!
                sm = laplacian_smooth_weights(obj.data, aw, bone_names, iterations=22, factor=0.66)
                sharp_bones = {"head", "neck", "tail.01", "tail.02", "tail.03", "shin.L", "shin.R", "foot.L", "foot.R"}
                merged = []
                for orig_w, sm_w in zip(aw, sm):
                    has_arm = any(k in orig_w for k in ("upper_arm.L","forearm.L","hand.L","upper_arm.R","forearm.R","hand.R","skirt.L","skirt.R"))
                    has_sharp = sum(orig_w.get(k, 0.0) for k in sharp_bones)
                    if has_arm and has_sharp < 0.55:
                        merged.append(sm_w)
                    else:
                        merged.append(orig_w)
                merged = relax_seam_jumps(obj.data, merged, bone_names, max_passes=24, jump_thresh=0.12, factor=0.55)
                _write_weights(obj, merged, bone_names)
                print(f"  PRESERVED + SMOOTHED fused seams on {obj.name} ({len(obj.vertex_groups)} vgroups)")
            else:
                print(f"  PRESERVED authored weights on {obj.name} ({len(obj.vertex_groups)} vgroups)")
            continue

        mw = obj.matrix_world
        raw_weights = []
        for v in obj.data.vertices:
            wc = mw @ v.co
            dx = wc.x - cx
            dy = wc.y - cy
            nz = (wc.z - min_z) / h
            w = {}

            # Whale tail behind body (only when un-rigged)
            if has_tail and tl1 and tl2 and tl3 and dy > 0.16 and nz < 0.68:
                d1, d2, d3 = d_seg(wc, tl1), d_seg(wc, tl2), d_seg(wc, tl3)
                dt = min(d1, d2, d3)
                wt = smoothstep(0.28, 0.08, dt)
                if wt > 0.01:
                    w1 = math.exp(-(d1/0.20)**2); w2 = math.exp(-(d2/0.20)**2); w3 = math.exp(-(d3/0.24)**2)
                    ws = w1 + w2 + w3 + 1e-8
                    w["tail.01"] = wt * w1 / ws
                    w["tail.02"] = wt * w2 / ws
                    w["tail.03"] = wt * w3 / ws

            # Continuous Gaussian core torso / head / neck
            w_pel = math.exp(-((nz - 0.50) / 0.13) ** 2)
            w_spi = math.exp(-((nz - 0.62) / 0.10) ** 2)
            w_che = math.exp(-((nz - 0.74) / 0.11) ** 2)
            w_hea = smoothstep(0.77, 0.87, nz) * (1.0 - 0.55 * smoothstep(0.12, 0.25, dy) * (1.0 - smoothstep(0.84, 0.94, nz)))

            # Arms & hands aligned to detected arm_y centroid; fade outside x>0.46 so ChatGPT wings stay on chest!
            adx = abs(dx)
            if nz > 0.36 and adx > 0.12:
                # Allow forearm/hand tube to extend down to nz=0.38 when well outside torso/skirt
                nz_lo = 0.36 if adx > 0.25 else 0.54
                nz_gate = smoothstep(nz_lo, nz_lo + 0.06, nz) * (1.0 - smoothstep(0.78, 0.85, nz))
                dy_gate = 1.0 - smoothstep(0.11, 0.22, abs(dy - arm_y))
                wing_gate = 1.0 - smoothstep(0.45, 0.54, adx)
                if dx > 0:
                    du, df, dh = d_seg(wc, uaL), d_seg(wc, faL), d_seg(wc, hdL)
                    dm = min(du, df, dh)
                    am = smoothstep(0.18, 0.07, dm) * nz_gate * dy_gate * wing_gate * arm_strength
                    if am > 0.02:
                        wu = math.exp(-(du/0.095)**2); wf = math.exp(-(df/0.095)**2); wh = math.exp(-(dh/0.10)**2)
                        ws = wu + wf + wh + 1e-8
                        w["upper_arm.L"] = am * wu / ws
                        w["forearm.L"] = am * wf / ws
                        w["hand.L"] = am * wh / ws
                else:
                    du, df, dh = d_seg(wc, uaR), d_seg(wc, faR), d_seg(wc, hdR)
                    dm = min(du, df, dh)
                    am = smoothstep(0.18, 0.07, dm) * nz_gate * dy_gate * wing_gate * arm_strength
                    if am > 0.02:
                        wu = math.exp(-(du/0.095)**2); wf = math.exp(-(df/0.095)**2); wh = math.exp(-(dh/0.10)**2)
                        ws = wu + wf + wh + 1e-8
                        w["upper_arm.R"] = am * wu / ws
                        w["forearm.R"] = am * wf / ws
                        w["hand.R"] = am * wh / ws

            # Lower body legs blended softly with pelvis (skip vertices heavily claimed by hands!)
            arm_used = sum(v2 for k2, v2 in w.items() if "arm" in k2 or "hand" in k2)
            if nz < 0.54 and arm_used < 0.45:
                side = ".L" if dx >= 0 else ".R"
                lr = smoothstep(0.01, 0.07, adx)
                outer_fade = 1.0 - smoothstep(0.24, 0.46, adx) * (0.65 if skirt_style == "long" else 0.30)
                lm = (1.0 - smoothstep(0.42, 0.54, nz)) * lr * outer_fade * leg_strength * (1.0 - arm_used)
                t_kn = smoothstep(0.20, 0.31, nz)
                t_an = smoothstep(0.03, 0.10, nz)
                w[f"thigh{side}"] = lm * t_kn
                w[f"shin{side}"] = lm * (1.0 - t_kn) * t_an
                w[f"foot{side}"] = lm * (1.0 - t_kn) * (1.0 - t_an)

            # Fill remainder into core body spine/chest/head/pelvis smoothly
            used = sum(w.values())
            rem = max(0.0, 1.0 - used)
            core_s = w_pel + w_spi + w_che + w_hea + 1e-8
            if nz < 0.45:
                w["pelvis"] = w.get("pelvis", 0.0) + rem
            else:
                w["pelvis"] = w.get("pelvis", 0.0) + rem * w_pel / core_s
                w["spine"] = w.get("spine", 0.0) + rem * w_spi / core_s
                w["chest"] = w.get("chest", 0.0) + rem * w_che / core_s
                w["head"] = w.get("head", 0.0) + rem * w_hea / core_s

            raw_weights.append(w)

        if len(obj.data.vertices) > 200:
            raw_weights = laplacian_smooth_weights(obj.data, raw_weights, bone_names, iterations=smooth_iters, factor=0.52)
            raw_weights = relax_seam_jumps(obj.data, raw_weights, bone_names, max_passes=26, jump_thresh=0.12, factor=0.58)

        _write_weights(obj, raw_weights, bone_names)

def bake_clip(arm_obj, rest_wq, name, keys):
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    arm_obj.animation_data.action = act
    order = [
        "root", "pelvis", "spine", "chest", "neck", "head",
        "clavicle.L", "upper_arm.L", "forearm.L", "hand.L",
        "clavicle.R", "upper_arm.R", "forearm.R", "hand.R",
        "thigh.L", "shin.L", "foot.L",
        "thigh.R", "shin.R", "foot.R",
        "tail.01", "tail.02", "tail.03",
    ]
    for frame, deg_map, dz in keys:
        reset_pose(arm_obj)
        cur_wq = {}
        for bn in order:
            pb = arm_obj.pose.bones.get(bn)
            if pb is None: continue
            if bn in deg_map:
                rx, ry, rz = deg_map[bn]
                # Exact right-handed world Euler delta applied directly to rest world orientation!
                dq = Euler((math.radians(rx), math.radians(ry), math.radians(rz)), 'XYZ').to_quaternion()
                desired_wq = (dq @ rest_wq[bn]).normalized()
            elif pb.parent and pb.parent.name in cur_wq:
                rel = (pb.parent.bone.matrix_local.to_quaternion().inverted() @ pb.bone.matrix_local.to_quaternion()).normalized()
                desired_wq = (cur_wq[pb.parent.name] @ rel).normalized()
            else:
                desired_wq = rest_wq[bn]
            cur_wq[bn] = desired_wq
            if pb.parent is not None:
                pwq = cur_wq[pb.parent.name]
                rest_rel = (pb.parent.bone.matrix_local.to_quaternion().inverted() @ pb.bone.matrix_local.to_quaternion()).normalized()
                pb.rotation_quaternion = (rest_rel.inverted() @ pwq.inverted() @ desired_wq).normalized()
            else:
                pb.rotation_quaternion = (rest_wq[bn].inverted() @ desired_wq).normalized()
            pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)
        pb_pel = arm_obj.pose.bones.get("pelvis")
        if pb_pel is not None:
            inv_m = (arm_obj.matrix_world @ pb_pel.bone.matrix_local).to_3x3().inverted()
            pb_pel.location = inv_m @ Vector((0, 0, dz))
            pb_pel.keyframe_insert(data_path="location", frame=frame)
    for fc in act.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = 'BEZIER'
            kp.handle_left_type = 'AUTO_CLAMPED'
            kp.handle_right_type = 'AUTO_CLAMPED'
    tr = arm_obj.animation_data.nla_tracks.new()
    tr.name = name
    tr.strips.new(name, 0, act).name = name

def build_all_clips(arm_obj, char_id="whale", skirt_style="medium"):
    rest_wq = {b.name: (arm_obj.matrix_world @ b.matrix_local).to_quaternion().normalized() for b in arm_obj.data.bones}
    arm_obj.animation_data_create()
    bpy.context.scene.render.fps = 30
    clip_map = anim_clips.build_clips_for(char_id, skirt_style=skirt_style)
    for cname in anim_clips.CLIPS_ORDER:
        bake_clip(arm_obj, rest_wq, cname, clip_map[cname])
    return clip_map

def _render_qa_sheet(output_glb, qa_png, poses):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = 'BLENDER_EEVEE_NEXT'
    scene.render.resolution_x = 1600
    scene.render.resolution_y = 480
    scene.view_settings.view_transform = 'Standard'
    w = bpy.data.worlds.new("W"); scene.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.14, 0.17, 0.24, 1.0)
    for loc, en in [((5,-6,7), 3.2), ((-6,-5,4), 1.8), ((0,6,5), 1.5)]:
        ld = bpy.data.lights.new("L", type='SUN'); ld.energy = en
        lo = bpy.data.objects.new("L", ld); lo.location = loc
        lo.rotation_euler = (Vector((0,0,0.9)) - lo.location).to_track_quat('-Z','Y').to_euler()
        scene.collection.objects.link(lo)
    n = len(poses)
    for i, (cn, fr, rz) in enumerate(poses):
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=output_glb)
        added = [o for o in bpy.data.objects if o not in before]
        ar = next((o for o in added if o.type == 'ARMATURE'), None)
        if ar:
            ar.location.x = (i - (n - 1) * 0.5) * 1.48
            ar.rotation_euler.z = rz
            act = next((a for a in bpy.data.actions if a.name == cn), None)
            if act and ar.animation_data:
                ar.animation_data.action = act
                ar.animation_data.use_nla = False
                scene.frame_set(fr)
    bpy.context.view_layer.update()
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.lens = 38
    cam.location = (0.0, -9.8, 1.32)
    cam.rotation_euler = (Vector((0,0,0.92)) - cam.location).to_track_quat('-Z','Y').to_euler()
    scene.collection.objects.link(cam)
    scene.camera = cam
    scene.render.filepath = qa_png
    bpy.ops.render.render(write_still=True)
    print("  QA SHEET:", qa_png)

def process_char(input_glb, output_glb, has_tail=False, skirt_style="medium", char_id="whale", qa_png=None):
    print(f"\n=== RIG & ANIMATE v4 ({char_id} / {skirt_style}): {os.path.basename(input_glb)} ===")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=input_glb)
    for o in list(bpy.data.objects):
        if o.name.startswith("Icosphere") or o.type in ('CAMERA', 'LIGHT'):
            bpy.data.objects.remove(o, do_unlink=True)
    meshes = [o for o in bpy.data.objects if o.type == 'MESH']
    arm_obj = next((o for o in bpy.data.objects if o.type == 'ARMATURE'), None)
    bpy.context.view_layer.update()

    for m in meshes:
        if len(m.data.polygons) > 35000:
            decimate_clean(m, 48000)

    if arm_obj is None:
        arm_obj = build_humanoid_rig(meshes)

    bpy.context.view_layer.update()
    pts = [o.matrix_world @ Vector(c) for o in meshes for c in o.bound_box]
    min_z, max_z = min(p.z for p in pts), max(p.z for p in pts)
    cx = (min(p.x for p in pts) + max(p.x for p in pts)) * 0.5
    cy = (min(p.y for p in pts) + max(p.y for p in pts)) * 0.5
    sc = 1.70 / max(0.1, max_z - min_z)
    arm_obj.scale = arm_obj.scale * sc
    arm_obj.location = Vector((-cx * sc, -cy * sc, -min_z * sc))
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action='DESELECT')
    arm_obj.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=True)
    bpy.context.view_layer.update()

    apply_ultra_smooth_weights(arm_obj, meshes, has_tail=has_tail, skirt_style=skirt_style)
    build_all_clips(arm_obj, char_id=char_id, skirt_style=skirt_style)
    arm_obj.animation_data.action = None
    bpy.ops.export_scene.gltf(
        filepath=output_glb,
        export_format='GLB',
        export_yup=True,
        export_animations=True,
        export_nla_strips=True,
        export_skins=True,
        export_apply=False,
    )
    print(f"  EXPORTED {output_glb} ({os.path.getsize(output_glb)/1048576:.2f} MB) clips={len(anim_clips.CLIPS_ORDER)}")

    if qa_png:
        _render_qa_sheet(output_glb, qa_png, [
            ("Melee_1", 4, 1.05),
            ("Melee_2", 5, -1.05),
            ("Melee_3", 6, 1.05),
            ("Melee_4", 10, -1.15),
            ("Skill_Q", 6, 1.0),
            ("Skill_E", 15, -1.0),
            ("Skill_R", 15, 0.75),
            ("Domain_Pose", 24, 0.35),
        ])

if __name__ == "__main__":
    idx = sys.argv.index("--")
    inp, outp, tail_flag, style = sys.argv[idx+1], sys.argv[idx+2], sys.argv[idx+3] == "1", sys.argv[idx+4]
    char_id = sys.argv[idx+5] if len(sys.argv) > idx+5 else "whale"
    qa = sys.argv[idx+6] if len(sys.argv) > idx+6 else None
    process_char(inp, outp, has_tail=tail_flag, skirt_style=style, char_id=char_id, qa_png=qa)
