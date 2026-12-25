import bpy
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=r"D:\antigravity spacework\AI娘化3D格斗\tools\animations\glb\GLB\Punch_cross_right_2.glb")
for obj in bpy.data.objects:
    if obj.type == 'ARMATURE':
        print("ARM:", obj.name, "bones=", len(obj.data.bones))
        for b in obj.data.bones:
            print(f"  {b.name} <- {b.parent.name if b.parent else 'ROOT'}")
for act in bpy.data.actions:
    print("ACT:", act.name, act.frame_range[:])
