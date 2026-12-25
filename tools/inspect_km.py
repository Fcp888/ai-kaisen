import bpy
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=r"D:\antigravity spacework\AI娘化3D格斗\tools\animations\glb\KinemIQ_Mannequin.glb")
for o in bpy.data.objects:
    if o.type == 'ARMATURE':
        print("MANNEQUIN ARM:", o.name, "bones=", len(o.data.bones))
        for b in o.data.bones[:35]:
            print(f"  {b.name} <- {b.parent.name if b.parent else 'ROOT'}")
    elif o.type == 'MESH':
        print("MESH:", o.name, len(o.data.vertices))
print("=== Anim fcurves in Punch_cross_right_2.glb ===")
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=r"D:\antigravity spacework\AI娘化3D格斗\tools\animations\glb\GLB\Punch_cross_right_2.glb")
for a in bpy.data.actions:
    names = sorted(set(fc.data_path.split('"')[1] for fc in a.fcurves if '"' in fc.data_path))
    print("ACTION:", a.name, "bones referenced:", len(names), names[:20])
for o in bpy.data.objects[:12]:
    print("OBJ:", o.name, o.type, "parent=", o.parent.name if o.parent else None)
