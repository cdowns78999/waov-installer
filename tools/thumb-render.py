# WAOV per-avatar thumbnail (2026-12-02, widget 3.44). Blender headless:
#   blender -b --factory-startup -P thumb-render.py -- <pc.fbx> <out.png>
# Renders the avatar head to toe, slight 3/4 turn, studio light, dark purple background, 1200x900 (VRChat thumbnail size).
import bpy, sys, math
from mathutils import Vector
f, out = sys.argv[sys.argv.index('--') + 1:][:2]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=f)
import os
base = os.path.dirname(f)
for im in bpy.data.images:  # textures that sit in textures/ beside or above the fbx (Bee Guy palette)
    if im.filepath and not os.path.exists(bpy.path.abspath(im.filepath)):
        n = os.path.basename(im.filepath.replace(chr(92), '/'))
        for d in (base, os.path.join(base, 'textures'), os.path.join(base, '..', 'textures'), os.path.join(base, '..')):
            if os.path.exists(os.path.join(d, n)): im.filepath = os.path.join(d, n); im.reload(); break
ms = [o for o in bpy.context.scene.objects if o.type == 'MESH']
pts = [o.matrix_world @ Vector(c) for o in ms for c in o.bound_box]
lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
c = (lo + hi) / 2; h = hi.z - lo.z; w = max(hi.x - lo.x, hi.y - lo.y)
sc = bpy.context.scene
cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = 'ORTHO'; cam.data.ortho_scale = max(h * 1.06, w * 1.06 * 900 / 1200) * 1200 / 900
yaw = math.radians(20); d = 6.0
cam.location = (c.x + math.sin(yaw) * d, c.y - math.cos(yaw) * d, c.z)
cam.rotation_euler = (math.radians(90), 0, yaw)
sc.render.engine = 'BLENDER_WORKBENCH'
sh = sc.display.shading; sh.light = 'STUDIO'; sh.color_type = 'TEXTURE'; sh.show_cavity = True; sh.show_shadows = True
sh.background_type = 'VIEWPORT'; sh.background_color = (0.07, 0.03, 0.12)
try: sc.view_settings.view_transform = 'Standard'
except Exception: pass
sc.render.resolution_x = 1200; sc.render.resolution_y = 900; sc.render.film_transparent = False
sc.render.image_settings.file_format = 'PNG'; sc.render.filepath = out
bpy.ops.render.render(write_still=True)
print('THUMB ' + out)
