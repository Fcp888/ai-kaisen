import bpy, math, os
from mathutils import Vector

OUT = r"D:\antigravity spacework\AI娘化3D格斗\game\assets\props"
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = 'BLENDER_EEVEE_NEXT'
scene.render.resolution_x = 1280
scene.render.resolution_y = 540
scene.render.film_transparent = False
scene.view_settings.view_transform = 'Standard'
world = bpy.data.worlds.new("W")
scene.world = world
world.use_nodes = True
bg = world.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (0.04, 0.05, 0.09, 1.0)
bg.inputs["Strength"].default_value = 1.0

# Sun + fill lights
for loc, energy, color in [((6, -8, 10), 4.0, (1.0, 0.96, 0.92)), ((-7, -6, 5), 2.0, (0.55, 0.72, 1.0)), ((0, 8, 6), 2.5, (0.7, 0.85, 1.0))]:
    ld = bpy.data.lights.new("L", type='SUN')
    ld.energy = energy; ld.color = color
    lo = bpy.data.objects.new("L", ld)
    lo.location = loc
    bpy.context.collection.objects.link(lo)
    direction = Vector((0,0,0)) - lo.location
    lo.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()

def import_at(glb_name, pos, scale=1.0, rot=(0,0,0)):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(OUT, glb_name))
    added = [o for o in bpy.data.objects if o not in before]
    roots = [o for o in added if o.parent not in added]
    holder = bpy.data.objects.new("H_" + glb_name, None)
    bpy.context.collection.objects.link(holder)
    for r in roots:
        r.parent = holder
    holder.location = pos
    holder.scale = (scale, scale, scale)
    holder.rotation_euler = rot
    return holder

# Place Whale (side-3/4 view), Fengjin (front view), Gemini star (3/4 view)
import_at("giant_whale.glb", (-4.3, 0.0, 0.0), scale=0.80, rot=(0.0, 0.0, -1.05))
import_at("fengjin_stamp.glb", (0.7, 0.0, 0.0), scale=0.72, rot=(0, 0, 0.0))
import_at("gemini_star.glb", (4.5, 0.0, 0.05), scale=1.25, rot=(0.15, 0.25, -0.3))

cam_data = bpy.data.cameras.new("Cam")
cam_data.lens = 36
cam_obj = bpy.data.objects.new("Cam", cam_data)
cam_obj.location = (0.1, -12.0, 1.3)
direction = Vector((0.2, 0.0, 0.1)) - cam_obj.location
cam_obj.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()
bpy.context.collection.objects.link(cam_obj)
scene.camera = cam_obj

out_img = os.path.join(OUT, "props_preview_v2.png")
scene.render.filepath = out_img
bpy.ops.render.render(write_still=True)
print("Rendered", out_img)

