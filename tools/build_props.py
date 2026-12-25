import bpy, bmesh, math, json, os
from mathutils import Vector, Euler

OUT = r"D:\antigravity spacework\AI娘化3D格斗\game\assets\props"
PATHS_JSON = r"D:\antigravity spacework\AI娘化3D格斗\public\assets\fengjin_paths.json"

def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)

# 1) GIANT DEEPSEEK WHALE: Blender native Z-up, -Y forward -> exports directly to glTF Y-up, +Z forward!
def build_whale():
    clear_scene()
    # Profile along Blender Y (nose at -2.5, tail at +2.5), dorsal at +Z, width along X
    profile = [
        (0.00, 0.08, 0.06, -0.05),
        (0.04, 0.45, 0.36, -0.22),
        (0.10, 0.76, 0.60, -0.46),
        (0.18, 0.94, 0.72, -0.60),
        (0.28, 1.00, 0.76, -0.64),
        (0.40, 0.90, 0.70, -0.56),
        (0.52, 0.72, 0.58, -0.44),
        (0.64, 0.52, 0.45, -0.32),
        (0.76, 0.34, 0.32, -0.20),
        (0.88, 0.19, 0.20, -0.12),
        (0.96, 0.11, 0.13, -0.08),
        (1.00, 0.06, 0.08, -0.05),
    ]
    L = 5.0  # ~2.9x character height!
    seg_u = 32
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    rings = []
    for t, wx, ht, hb in profile:
        y = (t - 0.5) * L  # nose at -2.5, tail at +2.5
        ring = []
        for i in range(seg_u):
            ang = 2 * math.pi * i / seg_u
            cx = math.sin(ang) * wx
            cz_raw = math.cos(ang)
            cz = cz_raw * (ht if cz_raw >= 0 else -hb)
            arch = math.sin(t * math.pi) * 0.14
            ring.append(bm.verts.new((cx, y, cz + arch)))
        rings.append((t, ring))

    for ri in range(len(rings) - 1):
        t0, r0 = rings[ri]; t1, r1 = rings[ri + 1]
        for i in range(seg_u):
            ni = (i + 1) % seg_u
            f = bm.faces.new((r0[i], r1[i], r1[ni], r0[ni]))
            f.smooth = True
            for lp, (tx, ai) in zip(f.loops, [(t0, i), (t1, i), (t1, ni), (t0, ni)]):
                lp[uv_layer].uv = (tx, 0.5 * (1.0 - math.cos(2 * math.pi * ai / seg_u)))

    # Caps
    cn = bm.verts.new((0, -0.5*L - 0.05, 0.0))
    for i in range(seg_u):
        ni = (i + 1) % seg_u
        f = bm.faces.new((cn, rings[0][1][i], rings[0][1][ni])); f.smooth = True
        for lp in f.loops: lp[uv_layer].uv = (0.0, 0.5)
    ct = bm.verts.new((0, 0.5*L + 0.06, 0.02))
    for i in range(seg_u):
        ni = (i + 1) % seg_u
        f = bm.faces.new((ct, rings[-1][1][ni], rings[-1][1][i])); f.smooth = True
        for lp in f.loops: lp[uv_layer].uv = (1.0, 0.5)

    def add_fin(sections, mirror_x=False, uv_val=(0.45, 0.22)):
        frings = [[bm.verts.new((-p[0] if mirror_x else p[0], p[1], p[2])) for p in pts] for pts in sections]
        m = len(frings[0])
        for ri in range(len(frings) - 1):
            a, b = frings[ri], frings[ri + 1]
            for i in range(m):
                ni = (i + 1) % m
                vs = (a[i], a[ni], b[ni], b[i]) if mirror_x else (a[i], b[i], b[ni], a[ni])
                f = bm.faces.new(vs); f.smooth = True
                for lp in f.loops: lp[uv_layer].uv = uv_val
        tc = sum((v.co for v in frings[-1]), Vector()) / m
        tv = bm.verts.new(tc)
        for i in range(m):
            ni = (i + 1) % m
            vs = (tv, frings[-1][ni], frings[-1][i]) if mirror_x else (tv, frings[-1][i], frings[-1][ni])
            f = bm.faces.new(vs); f.smooth = True
            for lp in f.loops: lp[uv_layer].uv = uv_val

    # Swept pectoral flippers (root tucked neatly into body!)
    for mir in (False, True):
        secs = []
        for s in range(6):
            u = s / 5.0
            cx = 0.62 + u * 1.55
            cy = -0.85 + u * 1.05
            cz = -0.32 - u * 0.34 + (u**2) * 0.14
            thick = 0.12 * (1 - u*0.72) + 0.02
            chord = 0.48 * (1 - u*0.58)
            secs.append([(cx, cy + math.cos(2*math.pi*i/10)*chord, cz + math.sin(2*math.pi*i/10)*thick) for i in range(10)])
        add_fin(secs, mirror_x=mir, uv_val=(0.35, 0.25))

    # Seamless single wide tail fluke spanning left-to-right (-1.78 .. +1.78)!
    fluke_secs = []
    xs = [-1.78, -1.35, -0.85, -0.35, 0.0, 0.35, 0.85, 1.35, 1.78]
    for x in xs:
        u = abs(x) / 1.78
        cy = 2.40 + u * 0.68 - (1.0 - u) * 0.12  # graceful notch in center? keep solid!
        cz = 0.03 + math.sin(u * math.pi) * 0.05
        thick = 0.11 * (1 - u * 0.78) + 0.018
        chord = 0.48 * (1 - u * 0.72) + 0.10
        fluke_secs.append([(x, cy + math.cos(2*math.pi*i/10)*chord, cz + math.sin(2*math.pi*i/10)*thick) for i in range(10)])
    # Cap both wingtips cleanly
    frings = [[bm.verts.new(p) for p in pts] for pts in fluke_secs]
    for ri in range(len(frings) - 1):
        a, b = frings[ri], frings[ri + 1]
        for i in range(10):
            ni = (i + 1) % 10
            f = bm.faces.new((a[i], b[i], b[ni], a[ni])); f.smooth = True
            for lp in f.loops: lp[uv_layer].uv = (0.92, 0.14)
    for end_r, rev in [(frings[0], True), (frings[-1], False)]:
        tc = sum((v.co for v in end_r), Vector()) / 10
        tv = bm.verts.new(tc)
        for i in range(10):
            ni = (i + 1) % 10
            vs = (tv, end_r[ni], end_r[i]) if rev else (tv, end_r[i], end_r[ni])
            f = bm.faces.new(vs); f.smooth = True
            for lp in f.loops: lp[uv_layer].uv = (0.95, 0.12)

    # Dorsal fin curving backward (+Y) on top (+Z)
    dsecs = []
    for s in range(5):
        u = s / 4.0
        cy = 0.40 + u * 0.52
        cz = 0.50 + u * 0.60
        thick = 0.09 * (1 - u*0.72) + 0.016
        chord = 0.44 * (1 - u*0.70)
        dsecs.append([(math.sin(2*math.pi*i/8)*thick, cy + math.cos(2*math.pi*i/8)*chord, cz) for i in range(8)])
    add_fin(dsecs, mirror_x=False, uv_val=(0.55, 0.05))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("DeepSeekWhaleMesh")
    bm.to_mesh(mesh); bm.free()
    obj = bpy.data.objects.new("DeepSeekWhale", mesh)
    bpy.context.collection.objects.link(obj)
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True); bpy.context.view_layer.objects.active = obj
    sub = obj.modifiers.new("Subsurf", 'SUBSURF'); sub.levels = 1; sub.render_levels = 1
    bpy.ops.object.modifier_apply(modifier=sub.name)

    mat = bpy.data.materials.new("WhaleMat"); mat.use_nodes = True
    nt = mat.node_tree; bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.24
    bsdf.inputs["Coat Weight"].default_value = 0.65
    bsdf.inputs["Emission Strength"].default_value = 1.6
    ib = bpy.data.images.load(os.path.join(OUT, "whale_base.png")); ib.pack()
    tb = nt.nodes.new("ShaderNodeTexImage"); tb.image = ib
    nt.links.new(tb.outputs["Color"], bsdf.inputs["Base Color"])
    ie = bpy.data.images.load(os.path.join(OUT, "whale_emit.png")); ie.pack()
    te = nt.nodes.new("ShaderNodeTexImage"); te.image = ie
    nt.links.new(te.outputs["Color"], bsdf.inputs["Emission Color"])
    obj.data.materials.append(mat)

    # Undulating spine armature along Y (head -2.4 -> tail +3.1)
    arm_data = bpy.data.armatures.new("WhaleArmature")
    arm_obj = bpy.data.objects.new("WhaleArmature", arm_data)
    bpy.context.collection.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode='EDIT')
    by = [-2.4, -1.25, -0.1, 1.0, 2.0, 2.65, 3.2]
    prev = None
    for i in range(len(by) - 1):
        b = arm_data.edit_bones.new(f"Spine_{i}")
        b.head = (0, by[i], 0); b.tail = (0, by[i+1], 0)
        if prev: b.parent = prev; b.use_connect = True
        prev = b
    bpy.ops.object.mode_set(mode='OBJECT')

    for i in range(len(by) - 1): obj.vertex_groups.new(name=f"Spine_{i}")
    centers = [(by[i]+by[i+1])*0.5 for i in range(len(by)-1)]
    for v in obj.data.vertices:
        ws = [math.exp(-((v.co.y - c) / 0.92)**2) for c in centers]
        s = sum(ws) + 1e-8
        top = sorted([(w/s, i) for i, w in enumerate(ws)], reverse=True)[:4]
        ts = sum(w for w, _ in top) + 1e-8
        for w, i in top:
            obj.vertex_groups[f"Spine_{i}"].add([v.index], w/ts, 'REPLACE')
    mod = obj.modifiers.new("Armature", 'ARMATURE'); mod.object = arm_obj
    obj.parent = arm_obj

    arm_obj.animation_data_create()
    action = bpy.data.actions.new("swim_surge")
    arm_obj.animation_data.action = action
    bpy.context.scene.render.fps = 30
    for f in range(0, 31, 2):
        ph = 2 * math.pi * (f / 30.0)
        for i in range(len(by) - 1):
            pb = arm_obj.pose.bones[f"Spine_{i}"]
            pb.rotation_mode = 'XYZ'
            amp = 0.025 + i * 0.072
            pb.rotation_euler = (math.sin(ph - i * 0.72) * amp, 0, 0)
            pb.keyframe_insert(data_path="rotation_euler", frame=f)

    out_glb = os.path.join(OUT, "giant_whale.glb")
    bpy.ops.export_scene.gltf(filepath=out_glb, export_format='GLB', export_yup=True, export_animations=True)
    print("Exported v2", out_glb, os.path.getsize(out_glb), "B")

# 2) CLAUDE GIANT 3D "封禁" (Sharp simhei glyphs + deep crimson glow + dark steel + warning stripe frame!)
def build_fengjin():
    clear_scene()
    with open(PATHS_JSON, "r", encoding="utf-8") as f:
        data = json.load(f)

    mat_front = bpy.data.materials.new("FengjinCrimson"); mat_front.use_nodes = True
    b1 = mat_front.node_tree.nodes["Principled BSDF"]
    b1.inputs["Base Color"].default_value = (0.78, 0.02, 0.04, 1.0)
    b1.inputs["Metallic"].default_value = 0.25
    b1.inputs["Roughness"].default_value = 0.20
    b1.inputs["Emission Color"].default_value = (1.0, 0.04, 0.06, 1.0)
    b1.inputs["Emission Strength"].default_value = 1.9

    mat_dark = bpy.data.materials.new("FengjinSteel"); mat_dark.use_nodes = True
    b2 = mat_dark.node_tree.nodes["Principled BSDF"]
    b2.inputs["Base Color"].default_value = (0.04, 0.025, 0.035, 1.0)
    b2.inputs["Metallic"].default_value = 0.92
    b2.inputs["Roughness"].default_value = 0.28

    mat_stripe = bpy.data.materials.new("FengjinStripe"); mat_stripe.use_nodes = True
    nt = mat_stripe.node_tree; b3 = nt.nodes["Principled BSDF"]
    b3.inputs["Roughness"].default_value = 0.3
    b3.inputs["Emission Strength"].default_value = 1.15
    isp = bpy.data.images.load(os.path.join(OUT, "fengjin_stripe.png")); isp.pack()
    tsp = nt.nodes.new("ShaderNodeTexImage"); tsp.image = isp
    nt.links.new(tsp.outputs["Color"], b3.inputs["Base Color"])
    nt.links.new(tsp.outputs["Color"], b3.inputs["Emission Color"])

    root = bpy.data.objects.new("FengjinRoot", None)
    bpy.context.collection.objects.link(root)

    for idx, ch in enumerate(["封", "禁"]):
        curve = bpy.data.curves.new(f"Glyph_{ch}", type='CURVE')
        curve.dimensions = '2D'
        curve.fill_mode = 'BOTH'
        curve.extrude = 0.24
        curve.bevel_depth = 0.022
        curve.bevel_resolution = 1
        for c in data["chars"][ch]:
            sp = curve.splines.new('POLY')
            sp.points.add(len(c) - 1)
            for i, (px, py) in enumerate(c):
                sp.points[i].co = (px * 2.25, py * 2.25, 0.0, 1.0)
            sp.use_cyclic_u = True
        obj = bpy.data.objects.new(f"Char_{idx}", curve)
        bpy.context.collection.objects.link(obj)
        bpy.ops.object.select_all(action='DESELECT')
        obj.select_set(True); bpy.context.view_layer.objects.active = obj
        bpy.ops.object.convert(target='MESH')
        obj.data.materials.append(mat_front)
        obj.data.materials.append(mat_dark)
        for poly in obj.data.polygons:
            poly.material_index = 0 if abs(poly.normal.z) > 0.6 else 1
        obj.location = (-1.18 if idx == 0 else 1.18, 0.0, 0.06)
        obj.parent = root

    # Warning-stripe border frame around "封禁"
    W, H, T, D = 5.3, 3.05, 0.22, 0.34
    for loc, sc in [
        ((0,  H/2, 0), (W + T, T, D)),
        ((0, -H/2, 0), (W + T, T, D)),
        ((-W/2, 0, 0), (T, H, D)),
        (( W/2, 0, 0), (T, H, D)),
    ]:
        bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc)
        bo = bpy.context.active_object
        bo.scale = sc
        bo.data.materials.append(mat_stripe)
        bo.parent = root

    # Thin obsidian backing seal plate behind glyphs
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(0, 0, -0.06))
    bk = bpy.context.active_object
    bk.scale = (W - 0.1, H - 0.1, 0.06)
    bk.data.materials.append(mat_dark)
    bk.parent = root

    # Rotate upright in XZ facing Blender -Y (which exports cleanly to glTF +Z forward, +Y up!)
    root.rotation_euler = (math.pi / 2, 0, 0)
    out_glb = os.path.join(OUT, "fengjin_stamp.glb")
    bpy.ops.export_scene.gltf(filepath=out_glb, export_format='GLB', export_yup=True, export_apply=True)
    print("Exported v2", out_glb, os.path.getsize(out_glb), "B")

# 3) GEMINI 3D CRYSTAL 4-POINTED STAR (standing upright, thick gleaming gem facets!)
def build_gemini_star():
    clear_scene()
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    N = 64
    ring = []
    for i in range(N):
        t = 2 * math.pi * i / N
        p = 0.50
        c, s = abs(math.cos(t)), abs(math.sin(t))
        rad = ((c**p + s**p) ** (-1.0 / p)) * 0.95
        # Stand upright in XZ plane facing -Y!
        ring.append(bm.verts.new((math.cos(t) * rad, 0.0, math.sin(t) * rad)))
    v_front = bm.verts.new((0, -0.34, 0))
    v_back  = bm.verts.new((0,  0.34, 0))
    for i in range(N):
        ni = (i + 1) % N
        f1 = bm.faces.new((v_front, ring[ni], ring[i]))
        f2 = bm.faces.new((v_back,  ring[i], ring[ni]))
        for f in (f1, f2):
            f.smooth = False
            for lp in f.loops:
                co = lp.vert.co
                lp[uv_layer].uv = (co.x * 0.5 + 0.5, co.z * 0.5 + 0.5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("GeminiStarMesh")
    bm.to_mesh(mesh); bm.free()
    obj = bpy.data.objects.new("GeminiStar", mesh)
    bpy.context.collection.objects.link(obj)
    mat = bpy.data.materials.new("GeminiStarMat"); mat.use_nodes = True
    nt = mat.node_tree; bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.10
    bsdf.inputs["Metallic"].default_value = 0.35
    bsdf.inputs["Emission Strength"].default_value = 1.9
    ti = bpy.data.images.load(os.path.join(OUT, "gemini_star_grad.png")); ti.pack()
    tn = nt.nodes.new("ShaderNodeTexImage"); tn.image = ti
    nt.links.new(tn.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tn.outputs["Color"], bsdf.inputs["Emission Color"])
    obj.data.materials.append(mat)
    out_glb = os.path.join(OUT, "gemini_star.glb")
    bpy.ops.export_scene.gltf(filepath=out_glb, export_format='GLB', export_yup=True)
    print("Exported v2", out_glb, os.path.getsize(out_glb), "B")

build_whale()
build_fengjin()
build_gemini_star()
