import bpy, os

def inspect(path):
    print("\n===", os.path.basename(path), "===")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    total_v = total_f = 0
    for obj in bpy.data.objects:
        if obj.type == 'MESH':
            total_v += len(obj.data.vertices)
            total_f += len(obj.data.polygons)
            bb = [obj.matrix_world @ Vector(c) for c in obj.bound_box] if False else None
            sk = [k.name for k in obj.data.shape_keys.key_blocks] if obj.data.shape_keys else []
            print(f"  MESH {obj.name}: verts={len(obj.data.vertices)} polys={len(obj.data.polygons)} mats={len(obj.data.materials)} vgroups={len(obj.vertex_groups)} sk={len(sk)}")
        elif obj.type == 'ARMATURE':
            print(f"  ARMATURE {obj.name}: bones={len(obj.data.bones)}")
            for b in obj.data.bones[:35]:
                p = b.parent.name if b.parent else None
                print(f"    bone: {b.name} (parent={p}) head=({b.head_local.x:.2f},{b.head_local.y:.2f},{b.head_local.z:.2f}) tail=({b.tail_local.x:.2f},{b.tail_local.y:.2f},{b.tail_local.z:.2f})")
            if len(obj.data.bones) > 35:
                print(f"    ... +{len(obj.data.bones)-35} more bones")
    for act in bpy.data.actions:
        print(f"  ACTION {act.name}: range={act.frame_range[:]}")
    print(f"  TOTAL verts={total_v} polys={total_f}")

whale = [os.path.join(r, f) for r, _, fs in os.walk(r"D:\antigravity spacework\AI娘化3D格斗\assets\extracted\whale-adult") for f in fs if f.endswith(".glb")][0]
inspect(whale)
inspect(r"D:\antigravity spacework\AI娘化3D格斗\tools\animations\glb\Punch_cross_right_2.glb")
