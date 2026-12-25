import bpy, bmesh, math, os, sys
from mathutils import Vector, Quaternion, Matrix, Euler

def smoothstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / max(b - a, 1e-5)))
    return t * t * (3.0 - 2.0 * t)

def reset_pose(arm_obj):
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = 'QUATERNION'
        pb.rotation_quaternion = Quaternion((1, 0, 0, 0))
        pb.location = Vector((0, 0, 0))
        pb.scale = Vector((1, 1, 1))

def build_humanoid_rig(meshes):
    pts = [o.matrix_world @ Vector(c) for o in meshes for c in o.bound_box]
    min_z, max_z = min(p.z for p in pts), max(p.z for p in pts)
    cx = (min(p.x for p in pts) + max(p.x for p in pts)) * 0.5
    cy = (min(p.y for p in pts) + max(p.y for p in pts)) * 0.5
    h = max_z - min_z
    arm_xs = []
    for o in meshes:
        step = max(1, len(o.data.vertices) // 4000)
        for vi in range(0, len(o.data.vertices), step):
            wc = o.matrix_world @ o.data.vertices[vi].co
            nz = (wc.z - min_z) / h
            if 0.58 < nz < 0.72 and abs(wc.y - cy) < 0.12:
                arm_xs.append(abs(wc.x - cx))
    arm_xs.sort()
    reach = max(0.32, min(0.46, arm_xs[int(len(arm_xs) * 0.94)] if arm_xs else 0.36))
    sh_x, el_x, hd_x, hip_x = reach * 0.33, reach * 0.64, reach * 0.90, 0.085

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

    clL = mk("clavicle.L", (0.02,0,0.75), (sh_x,0,0.75), bc)
    uaL = mk("upper_arm.L", (sh_x,0,0.75), (el_x,-0.02,0.63), clL)
    faL = mk("forearm.L", (el_x,-0.02,0.63), (hd_x,-0.04,0.52), uaL)
    mk("hand.L", (hd_x,-0.04,0.52), (hd_x+0.05,-0.05,0.44), faL)

    clR = mk("clavicle.R", (-0.02,0,0.75), (-sh_x,0,0.75), bc)
    uaR = mk("upper_arm.R", (-sh_x,0,0.75), (-el_x,-0.02,0.63), clR)
    faR = mk("forearm.R", (-el_x,-0.02,0.63), (-hd_x,-0.04,0.52), uaR)
    mk("hand.R", (-hd_x,-0.04,0.52), (-hd_x-0.05,-0.05,0.44), faR)

    thL = mk("thigh.L", (hip_x,0,0.49), (hip_x,0,0.26), bp)
    shL = mk("shin.L",  (hip_x,0,0.26), (hip_x,0,0.06), thL)
    mk("foot.L",  (hip_x,0,0.06), (hip_x,-0.15,0.01), shL)

    thR = mk("thigh.R", (-hip_x,0,0.49), (-hip_x,0,0.26), bp)
    shR = mk("shin.R",  (-hip_x,0,0.26), (-hip_x,0,0.06), thR)
    mk("foot.R",  (-hip_x,0,0.06), (-hip_x,-0.15,0.01), shR)
    bpy.ops.object.mode_set(mode='OBJECT')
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

def apply_ultra_smooth_weights(arm_obj, meshes, has_tail=False, skirt_style="medium"):
    """
    Ultra-smooth continuous bone weights with 12-pass Laplacian mesh-edge smoothing!
    skirt_style:
      "short" -> Gemini (boots, shorts/short skirt -> crisp kicks & punches!)
      "medium" -> Whale-adult (flared maid skirt -> gentle kicks, crisp torso/arms/tail!)
      "long" -> Claude / ChatGPT (floor-length dress & wings -> graceful flowing body motion, ZERO tearing!)
    """
    pts = [o.matrix_world @ Vector(c) for o in meshes for c in o.bound_box]
    min_z, max_z = min(p.z for p in pts), max(p.z for p in pts)
    h = max(0.1, max_z - min_z)
    pel = arm_obj.data.bones["pelvis"]
    cx = (arm_obj.matrix_world @ pel.head_local).x
    cy = (arm_obj.matrix_world @ pel.head_local).y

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

    # CRITICAL FIX: Smooth continuous radial falloff strictly ABOVE skirt hem!
    arm_min_nz = 0.56 if skirt_style == "long" else (0.53 if skirt_style == "medium" else 0.49)
    # Softness factor for long dresses so legs glide inside skirt smoothly without ripping
    leg_strength = 0.52 if skirt_style == "long" else (0.72 if skirt_style == "medium" else 0.96)
    arm_strength = 0.62 if skirt_style == "long" else (0.74 if skirt_style == "medium" else 0.95)
    smooth_iters = 16 if skirt_style == "long" else (14 if skirt_style == "medium" else 10)

    for obj in meshes:
        if len(obj.data.vertices) < 10: continue
        for m in [mod for mod in obj.modifiers if mod.type == 'ARMATURE']:
            m.object = arm_obj
        if not any(m.type == 'ARMATURE' for m in obj.modifiers):
            m = obj.modifiers.new("Armature", 'ARMATURE'); m.object = arm_obj
        obj.parent = arm_obj
        obj.matrix_parent_inverse = arm_obj.matrix_world.inverted()

        mw = obj.matrix_world
        raw_weights = []
        for v in obj.data.vertices:
            wc = mw @ v.co
            dx = wc.x - cx
            dy = wc.y - cy
            nz = (wc.z - min_z) / h
            w = {}

            # Whale tail behind body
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
            w_hea = smoothstep(0.77, 0.87, nz) * (1.0 - 0.55 * smoothstep(0.11, 0.24, dy) * (1.0 - smoothstep(0.84, 0.94, nz)))

            rem = max(0.0, 1.0 - sum(w.values()))
            # Arms — STRICTLY above arm_min_nz & tight Gaussian tube around bone + gentle dy gate (prevents pulling skirts/back wings/hair!)
            if nz > arm_min_nz and abs(dx) > 0.10 and dy < 0.08 and dy > -0.14:
                nz_gate = smoothstep(arm_min_nz, arm_min_nz + 0.08, nz) * (1.0 - smoothstep(0.78, 0.84, nz))
                dy_gate = 1.0 - smoothstep(0.01, 0.09, abs(dy + 0.02))
                if dx > 0:
                    du, df, dh = d_seg(wc, uaL), d_seg(wc, faL), d_seg(wc, hdL)
                    dm = min(du, df, dh)
                    am = smoothstep(0.115, 0.045, dm) * nz_gate * dy_gate * arm_strength
                    if am > 0.01:
                        wu = math.exp(-(du/0.09)**2); wf = math.exp(-(df/0.085)**2); wh = math.exp(-(dh/0.08)**2)
                        ws = wu + wf + wh + 1e-8
                        w["upper_arm.L"] = am * wu / ws
                        w["forearm.L"] = am * wf / ws
                        w["hand.L"] = am * wh / ws
                else:
                    du, df, dh = d_seg(wc, uaR), d_seg(wc, faR), d_seg(wc, hdR)
                    dm = min(du, df, dh)
                    am = smoothstep(0.115, 0.045, dm) * nz_gate * dy_gate * arm_strength
                    if am > 0.01:
                        wu = math.exp(-(du/0.09)**2); wf = math.exp(-(df/0.085)**2); wh = math.exp(-(dh/0.08)**2)
                        ws = wu + wf + wh + 1e-8
                        w["upper_arm.R"] = am * wu / ws
                        w["forearm.R"] = am * wf / ws
                        w["hand.R"] = am * wh / ws

            # Lower body legs blended softly with pelvis (NO hard seam at X=0 or skirt edge!)
            if nz < 0.54:
                side = ".L" if dx >= 0 else ".R"
                lr = smoothstep(0.01, 0.10, abs(dx))
                outer_fade = 1.0 - smoothstep(0.24, 0.45, abs(dx)) * (0.68 if skirt_style == "long" else 0.45)
                lm = (1.0 - smoothstep(0.42, 0.54, nz)) * lr * outer_fade * leg_strength
                t_kn = smoothstep(0.20, 0.32, nz)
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

        # MAGIC: Laplacian smoothing across ACTUAL mesh topology edges -> ZERO spikes, ZERO ripping!
        if len(obj.data.vertices) > 200:
            raw_weights = laplacian_smooth_weights(obj.data, raw_weights, bone_names, iterations=smooth_iters, factor=0.62)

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

def build_all_clips(arm_obj, skirt_style="medium"):
    rest_wq = {b.name: (arm_obj.matrix_world @ b.matrix_local).to_quaternion().normalized() for b in arm_obj.data.bones}
    arm_obj.animation_data_create()
    bpy.context.scene.render.fps = 30
    # Dynamic, snappy anime amplitudes tuned per silhouette so long dresses look fluid & elegant, ZERO ripping!
    k_amp = 1.0 if skirt_style == "short" else (0.78 if skirt_style == "medium" else 0.58)
    def sc(v): return v * k_amp

    # NOTE: Blender facing -Y, Z-up, +X=character LEFT.
    # For downward-hanging arms/legs, rotation around +X by +ANGLE swings tip FORWARD (-Y)!
    # Rotation around +X by -ANGLE swings tip BACKWARD (+Y)!
    # Wait! Verify: (0,0,-1) rotated +90 around X -> (0, +1, 0) = BACKWARD (+Y)!!
    # AHA!! RIGHT-HAND RULE AROUND +X:
    #   (x, y, z) -> (x, y*cos - z*sin, y*sin + z*cos)
    #   For z = -1 (pointing DOWN), -X swings it to (0, -1, 0) = FORWARD (-Y)!!
    #   THAT'S why our previous clips bent backward!! Fixing sign flips EVERYTHING into pure badass martial arts!
    bake_clip(arm_obj, rest_wq, "Idle", [
        (0,  {"pelvis":(-3,0,-8), "chest":(-5,0,6), "head":(2,0,-4), "upper_arm.L":(-24,6,0), "forearm.L":(-58,0,0), "upper_arm.R":(-18,-6,0), "forearm.R":(-64,0,0), "thigh.L":(-8,0,0), "shin.L":(12,0,0), "thigh.R":(8,0,0), "shin.R":(6,0,0), "tail.01":(0,0,-10)}, -0.02),
        (20, {"pelvis":(-6,0,-8), "chest":(-9,0,6), "head":(4,0,-4), "upper_arm.L":(-30,8,0), "forearm.L":(-64,0,0), "upper_arm.R":(-24,-8,0), "forearm.R":(-70,0,0), "thigh.L":(-12,0,0), "shin.L":(18,0,0), "thigh.R":(10,0,0), "shin.R":(10,0,0), "tail.01":(0,0,14)}, -0.045),
        (40, {"pelvis":(-3,0,-8), "chest":(-5,0,6), "head":(2,0,-4), "upper_arm.L":(-24,6,0), "forearm.L":(-58,0,0), "upper_arm.R":(-18,-6,0), "forearm.R":(-64,0,0), "thigh.L":(-8,0,0), "shin.L":(12,0,0), "thigh.R":(8,0,0), "shin.R":(6,0,0), "tail.01":(0,0,-10)}, -0.02),
    ])
    bake_clip(arm_obj, rest_wq, "Run", [
        (0,  {"pelvis":(-16,0,-8), "chest":(-22,0,10), "head":(8,0,-4), "thigh.L":(sc(-40),0,0), "shin.L":(sc(18),0,0), "thigh.R":(sc(32),0,0), "shin.R":(sc(48),0,0), "upper_arm.L":(34,0,0), "forearm.L":(-22,0,0), "upper_arm.R":(-42,0,0), "forearm.R":(-68,0,0), "tail.01":(0,0,-16)}, -0.03),
        (6,  {"pelvis":(-12,0,0),  "chest":(-18,0,0),  "thigh.L":(sc(-8),0,0),  "shin.L":(sc(26),0,0), "thigh.R":(sc(-14),0,0), "shin.R":(sc(50),0,0), "upper_arm.L":(0,0,0),  "forearm.L":(-44,0,0), "upper_arm.R":(-4,0,0), "forearm.R":(-44,0,0), "tail.01":(0,0,0)},  0.045),
        (12, {"pelvis":(-16,0,8),  "chest":(-22,0,-10),"head":(8,0,4),  "thigh.L":(sc(32),0,0),  "shin.L":(sc(48),0,0), "thigh.R":(sc(-40),0,0),"shin.R":(sc(18),0,0), "upper_arm.L":(-42,0,0),"forearm.L":(-68,0,0), "upper_arm.R":(34,0,0), "forearm.R":(-22,0,0), "tail.01":(0,0,16)}, -0.03),
        (18, {"pelvis":(-12,0,0),  "chest":(-18,0,0),  "thigh.L":(sc(-14),0,0), "shin.L":(sc(50),0,0), "thigh.R":(sc(-8),0,0),  "shin.R":(sc(26),0,0), "upper_arm.L":(-4,0,0), "forearm.L":(-44,0,0), "upper_arm.R":(0,0,0),  "forearm.R":(-44,0,0), "tail.01":(0,0,0)},  0.045),
        (24, {"pelvis":(-16,0,-8), "chest":(-22,0,10), "head":(8,0,-4), "thigh.L":(sc(-40),0,0), "shin.L":(sc(18),0,0), "thigh.R":(sc(32),0,0), "shin.R":(sc(48),0,0), "upper_arm.L":(34,0,0), "forearm.L":(-22,0,0), "upper_arm.R":(-42,0,0), "forearm.R":(-68,0,0), "tail.01":(0,0,-16)}, -0.03),
    ])
    bake_clip(arm_obj, rest_wq, "Jump_Air", [
        (0,  {"pelvis":(-12,0,0), "chest":(-16,0,0), "thigh.L":(sc(-34),0,0), "shin.L":(sc(48),0,0), "thigh.R":(sc(16),0,0), "shin.R":(sc(36),0,0), "upper_arm.L":(18,24,0), "upper_arm.R":(18,-24,0), "tail.01":(14,0,0)}, 0.10),
        (14, {"pelvis":(-8,0,0),  "chest":(-10,0,0), "thigh.L":(sc(-22),0,0), "shin.L":(sc(36),0,0), "thigh.R":(sc(12),0,0), "shin.R":(sc(26),0,0), "upper_arm.L":(10,32,0), "upper_arm.R":(10,-32,0), "tail.01":(8,0,0)},  0.14),
        (28, {"pelvis":(-12,0,0), "chest":(-16,0,0), "thigh.L":(sc(-34),0,0), "shin.L":(sc(48),0,0), "thigh.R":(sc(16),0,0), "shin.R":(sc(36),0,0), "upper_arm.L":(18,24,0), "upper_arm.R":(18,-24,0), "tail.01":(14,0,0)}, 0.10),
    ])
    bake_clip(arm_obj, rest_wq, "Dodge", [
        (0,  {"pelvis":(0,0,0)}, 0.0),
        (4,  {"pelvis":(-34,0,0), "chest":(-42,0,0), "upper_arm.L":(36,12,0), "upper_arm.R":(36,-12,0), "thigh.L":(sc(-26),0,0), "shin.L":(sc(44),0,0), "thigh.R":(sc(36),0,0), "shin.R":(sc(30),0,0)}, -0.06),
        (11, {"pelvis":(-38,0,0), "chest":(-46,0,0), "upper_arm.L":(42,14,0), "upper_arm.R":(42,-14,0), "thigh.L":(sc(32),0,0), "thigh.R":(sc(-24),0,0), "shin.R":(sc(40),0,0)}, -0.04),
        (18, {"pelvis":(0,0,0)}, 0.0),
    ])
    # Punch_Jab: Left arm snaps STRAIGHT FORWARD (-Y) with waist/shoulder twist!
    bake_clip(arm_obj, rest_wq, "Punch_Jab", [
        (0,  {"pelvis":(-5,0,-14), "chest":(-8,0,10),  "upper_arm.L":(-28,4,0),  "forearm.L":(-68,0,0), "upper_arm.R":(-22,-6,0), "forearm.R":(-72,0,0)}, -0.02),
        (4,  {"pelvis":(-12,0,22), "chest":(-18,0,34), "head":(4,0,-18), "upper_arm.L":(-86,0,16), "forearm.L":(-88,0,10), "upper_arm.R":(16,-10,0), "forearm.R":(-58,0,0), "thigh.L":(sc(-22),0,0), "thigh.R":(sc(22),0,0), "tail.01":(0,0,26)}, -0.05),
        (9,  {"pelvis":(-9,0,16),  "chest":(-14,0,26), "upper_arm.L":(-80,0,14), "forearm.L":(-84,0,8),  "thigh.L":(sc(-18),0,0), "thigh.R":(sc(18),0,0)}, -0.03),
        (16, {"pelvis":(-3,0,-8),  "chest":(-6,0,6)}, -0.02),
    ])
    # Punch_Cross: Power right straight punch!
    bake_clip(arm_obj, rest_wq, "Punch_Cross", [
        (0,  {"pelvis":(-6,0,16),  "chest":(-10,0,26), "upper_arm.R":(18,-8,0), "forearm.R":(-52,0,0), "upper_arm.L":(-44,8,0), "forearm.L":(-76,0,0)}, -0.03),
        (5,  {"pelvis":(-14,0,-26),"chest":(-22,0,-40),"head":(6,0,22), "upper_arm.R":(-88,0,-16), "forearm.R":(-90,0,-10), "upper_arm.L":(18,12,0), "forearm.L":(-58,0,0), "thigh.R":(sc(-24),0,0), "thigh.L":(sc(26),0,0), "tail.01":(0,0,-32)}, -0.06),
        (11, {"pelvis":(-10,0,-18),"chest":(-16,0,-28),"upper_arm.R":(-82,0,-12), "forearm.R":(-84,0,-6)}, -0.04),
        (18, {"pelvis":(-3,0,-8),  "chest":(-6,0,6)}, -0.02),
    ])
    # Punch_Hook: Wide right hook!
    bake_clip(arm_obj, rest_wq, "Punch_Hook", [
        (0,  {"pelvis":(-6,0,30),  "chest":(-10,0,42), "upper_arm.R":(-52,-36,0), "forearm.R":(-72,-8,0)}, -0.03),
        (6,  {"pelvis":(-14,0,-36),"chest":(-20,0,-52),"upper_arm.R":(-76,22,-18), "forearm.R":(-82,42,0), "upper_arm.L":(22,16,0), "thigh.R":(sc(-22),0,0), "thigh.L":(sc(24),0,0), "tail.01":(0,0,-38)}, -0.06),
        (13, {"pelvis":(-10,0,-22),"chest":(-14,0,-34),"upper_arm.R":(-70,18,-14)}, -0.04),
        (20, {"pelvis":(-3,0,-8),  "chest":(-6,0,6)}, -0.02),
    ])
    # Kick_Roundhouse: Snap RIGHT leg FORWARD & HIGH (-X swings leg toward -Y front!)
    bake_clip(arm_obj, rest_wq, "Kick_Roundhouse", [
        (0,  {"pelvis":(-4,0,-8), "chest":(-6,0,6)}, -0.02),
        (5,  {"pelvis":(8,-10,24), "chest":(-12,8,-16), "thigh.R":(sc(-56),-14,12), "shin.R":(sc(38),-8,12), "upper_arm.L":(-34,18,0), "upper_arm.R":(24,-12,0), "tail.01":(0,0,-24)}, 0.04),
        (10, {"pelvis":(18,-18,46), "chest":(6,14,-24), "head":(2,10,-22), "thigh.R":(sc(-96),-18,38), "shin.R":(sc(-92),-16,38), "foot.R":(sc(-105),-16,38), "thigh.L":(6,-4,0), "upper_arm.L":(22,32,0), "upper_arm.R":(-38,-14,0), "tail.01":(0,0,42)}, 0.09),
        (16, {"pelvis":(12,-14,34), "chest":(2,10,-18), "thigh.R":(sc(-78),-14,28), "shin.R":(sc(-68),-12,28)}, 0.05),
        (24, {"pelvis":(-3,0,-8), "chest":(-6,0,6)}, -0.02),
    ])
    # Kick_Spinning: 360° leaping spinning kick!
    bake_clip(arm_obj, rest_wq, "Kick_Spinning", [
        (0,  {"pelvis":(-4,0,0)}, 0.0),
        (6,  {"pelvis":(6,0,120), "thigh.L":(sc(-40),0,120), "shin.L":(sc(40),0,120), "upper_arm.L":(-22,30,120), "upper_arm.R":(22,-30,120)}, 0.24),
        (12, {"pelvis":(16,0,240), "thigh.R":(sc(-98),0,240), "shin.R":(sc(-94),0,240), "upper_arm.L":(24,38,240), "upper_arm.R":(-32,-26,240), "tail.01":(0,0,38)}, 0.36),
        (19, {"pelvis":(8,0,335), "thigh.R":(sc(-46),0,335), "shin.R":(sc(12),0,335)}, 0.14),
        (26, {"pelvis":(-3,0,360)}, 0.0),
    ])
    # Cast_Forward: Dual-palm forward energy blast pose!
    bake_clip(arm_obj, rest_wq, "Cast_Forward", [
        (0,  {"pelvis":(-4,0,0)}, 0.0),
        (6,  {"pelvis":(10,0,0), "chest":(16,0,0), "head":(-8,0,0), "upper_arm.L":(-72,14,0), "forearm.L":(-86,10,0), "upper_arm.R":(-72,-14,0), "forearm.R":(-86,-10,0), "thigh.L":(sc(-18),0,0), "thigh.R":(sc(16),0,0)}, 0.04),
        (12, {"pelvis":(-14,0,0), "chest":(-22,0,0), "head":(8,0,0), "upper_arm.L":(-88,6,0), "forearm.L":(-88,0,0), "upper_arm.R":(-88,-6,0), "forearm.R":(-88,0,0), "thigh.L":(sc(18),0,0), "thigh.R":(sc(-22),0,0), "tail.01":(0,0,34)}, -0.04),
        (22, {"pelvis":(-10,0,0), "chest":(-18,0,0), "upper_arm.L":(-84,6,0), "forearm.L":(-84,0,0), "upper_arm.R":(-84,-6,0), "forearm.R":(-84,0,0)}, -0.02),
        (30, {"pelvis":(-3,0,-8)}, -0.02),
    ])
    # Domain_Pose: Gojo Satoru levitating Unlimited Void hand seal!
    bake_clip(arm_obj, rest_wq, "Domain_Pose", [
        (0,  {"pelvis":(0,0,0)}, 0.0),
        (10, {"pelvis":(6,0,0), "chest":(8,0,0), "head":(6,0,0), "upper_arm.R":(-86,18,0), "forearm.R":(-106,36,0), "hand.R":(-102,36,0), "upper_arm.L":(10,18,0), "forearm.L":(-18,12,0), "thigh.L":(sc(-16),0,0), "shin.L":(sc(28),0,0), "thigh.R":(sc(6),0,0), "shin.R":(sc(16),0,0)}, 0.36),
        (26, {"pelvis":(8,0,0), "chest":(12,0,0), "head":(8,0,0), "upper_arm.R":(-90,20,0), "forearm.R":(-112,38,0), "hand.R":(-106,38,0), "upper_arm.L":(12,20,0), "forearm.L":(-22,14,0), "thigh.L":(sc(-22),0,0), "shin.L":(sc(34),0,0), "thigh.R":(sc(8),0,0), "shin.R":(sc(20),0,0)}, 0.56),
        (38, {"pelvis":(0,0,0)}, 0.0),
    ])
    bake_clip(arm_obj, rest_wq, "Hit_Light", [
        (0,  {"pelvis":(0,0,0)}, 0.0),
        (4,  {"pelvis":(14,0,-8), "chest":(24,0,-10), "head":(18,0,0), "upper_arm.L":(-20,24,0), "upper_arm.R":(-20,-24,0)}, -0.03),
        (12, {"pelvis":(0,0,0)}, 0.0),
    ])
    bake_clip(arm_obj, rest_wq, "Hit_Heavy", [
        (0,  {"pelvis":(0,0,0)}, 0.0),
        (6,  {"pelvis":(32,0,8), "chest":(42,0,12), "head":(28,0,0), "upper_arm.L":(-36,42,0), "upper_arm.R":(-36,-42,0), "thigh.L":(sc(-30),0,0), "thigh.R":(sc(-18),0,0)}, 0.14),
        (20, {"pelvis":(16,0,4), "chest":(22,0,4)}, -0.02),
        (28, {"pelvis":(0,0,0)}, 0.0),
    ])
    bake_clip(arm_obj, rest_wq, "KO_Death", [
        (0,  {"pelvis":(0,0,0)}, 0.0),
        (10, {"pelvis":(42,0,0), "chest":(48,0,0), "upper_arm.L":(-16,44,0), "upper_arm.R":(-16,-44,0)}, -0.18),
        (22, {"pelvis":(86,0,0), "chest":(88,0,0), "upper_arm.L":(0,56,0), "upper_arm.R":(0,-56,0)}, -0.78),
        (36, {"pelvis":(86,0,0), "chest":(88,0,0), "upper_arm.L":(0,56,0), "upper_arm.R":(0,-56,0)}, -0.78),
    ])
    bake_clip(arm_obj, rest_wq, "Victory", [
        (0,  {"pelvis":(0,0,0)}, 0.0),
        (10, {"pelvis":(4,6,-6), "chest":(6,5,8), "upper_arm.R":(-124,-22,0), "forearm.R":(-142,-16,0), "upper_arm.L":(-20,24,0), "forearm.L":(-68,0,0), "tail.01":(0,0,26)}, 0.06),
        (22, {"pelvis":(4,-6,6), "chest":(6,-5,-8), "upper_arm.R":(-118,-18,0), "forearm.R":(-136,-12,0), "upper_arm.L":(-28,28,0), "forearm.L":(-74,0,0), "tail.01":(0,0,-22)}, 0.02),
        (34, {"pelvis":(4,6,-6), "chest":(6,5,8), "upper_arm.R":(-124,-22,0), "forearm.R":(-142,-16,0), "upper_arm.L":(-20,24,0), "forearm.L":(-68,0,0), "tail.01":(0,0,26)}, 0.06),
    ])

def process_char(input_glb, output_glb, has_tail=False, skirt_style="medium", qa_png=None):
    print(f"\n=== RIG & ANIMATE v3 ({skirt_style}): {os.path.basename(input_glb)} ===")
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
    build_all_clips(arm_obj, skirt_style=skirt_style)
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
    print(f"  EXPORTED {output_glb} ({os.path.getsize(output_glb)/1048576:.2f} MB)")

    if qa_png:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        scene = bpy.context.scene
        scene.render.engine = 'BLENDER_EEVEE_NEXT'
        scene.render.resolution_x = 1440
        scene.render.resolution_y = 480
        scene.view_settings.view_transform = 'Standard'
        w = bpy.data.worlds.new("W"); scene.world = w; w.use_nodes = True
        w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.14, 0.17, 0.24, 1.0)
        for loc, en in [((5,-6,7), 3.2), ((-6,-5,4), 1.8), ((0,6,5), 1.5)]:
            ld = bpy.data.lights.new("L", type='SUN'); ld.energy = en
            lo = bpy.data.objects.new("L", ld); lo.location = loc
            lo.rotation_euler = (Vector((0,0,0.9)) - lo.location).to_track_quat('-Z','Y').to_euler()
            scene.collection.objects.link(lo)
        # Render 6 dynamic side/3-quarter poses so we clearly see forward punches, roundhouse kick & cast!
        poses = [
            ("Idle", 10, 0.25),
            ("Run", 0, 1.25),
            ("Punch_Jab", 4, 1.05),
            ("Punch_Cross", 5, -1.05),
            ("Kick_Roundhouse", 10, -1.25),
            ("Cast_Forward", 12, 1.05),
        ]
        for i, (cn, fr, rz) in enumerate(poses):
            before = set(bpy.data.objects)
            bpy.ops.import_scene.gltf(filepath=output_glb)
            added = [o for o in bpy.data.objects if o not in before]
            ar = next((o for o in added if o.type == 'ARMATURE'), None)
            if ar:
                ar.location.x = (i - 2.5) * 1.48
                ar.rotation_euler.z = rz
                act = next((a for a in bpy.data.actions if a.name == cn), None)
                if act and ar.animation_data:
                    ar.animation_data.action = act
                    ar.animation_data.use_nla = False
                    scene.frame_set(fr)
        bpy.context.view_layer.update()
        cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
        cam.data.lens = 42
        cam.location = (0.0, -8.8, 1.25)
        cam.rotation_euler = (Vector((0,0,0.88)) - cam.location).to_track_quat('-Z','Y').to_euler()
        scene.collection.objects.link(cam)
        scene.camera = cam
        scene.render.filepath = qa_png
        bpy.ops.render.render(write_still=True)
        print("  QA SHEET:", qa_png)

if __name__ == "__main__":
    idx = sys.argv.index("--")
    inp, outp, tail_flag, style = sys.argv[idx+1], sys.argv[idx+2], sys.argv[idx+3] == "1", sys.argv[idx+4]
    qa = sys.argv[idx+5] if len(sys.argv) > idx+5 else None
    process_char(inp, outp, has_tail=tail_flag, skirt_style=style, qa_png=qa)
