# WAOV avatar measure (2026-12-02, --fix-the-review). Blender headless: blender -b --factory-startup -P measure-avatar.py -- <file.fbx>
# Prints RESULT {json}: tris, material_slots, meshes, skinned, height_m, thigh_angle (pelvis to thigh, VRChat wants ~180).
# Numbers checked against waov-comm/avatar-budget.txt by pack-zip.ps1. Matches the SDK (Bee Guy 151.8 here, 151.0 in the SDK).
import bpy, sys, json, math
from mathutils import Vector
f = sys.argv[sys.argv.index('--')+1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=f)
meshes=[o for o in bpy.context.scene.objects if o.type=='MESH']
tris=0; slots=0; skinned=0; mats=set()
for o in meshes:
    me=o.data; me.calc_loop_triangles(); tris+=len(me.loop_triangles); slots+=max(1,len(o.material_slots))
    for s in o.material_slots:
        if s.material: mats.add(s.material.name)
    if any(m.type=='ARMATURE' for m in o.modifiers) or o.find_armature(): skinned+=1
zs=[ (o.matrix_world @ Vector(c)).z for o in meshes for c in o.bound_box]
h=max(zs)-min(zs) if zs else 0
ang={}
arm=[o for o in bpy.context.scene.objects if o.type=='ARMATURE']
if arm:
    a=arm[0]; b=a.data.bones; M=a.matrix_world
    if 'Hips' in b and 'Spine' in b:
        up=(M@b['Spine'].head_local)-(M@b['Hips'].head_local)
        for side in ('Left','Right'):
            n=side+'UpperLeg'
            if n in b:
                leg=(M@b[n].tail_local)-(M@b[n].head_local)
                ang[side]=round(math.degrees(up.angle(leg)),1)
print('RESULT '+json.dumps({'file':f.replace(chr(92),'/').split('/')[-1],'tris':tris,'material_slots':slots,'unique_materials':len(mats),'meshes':len(meshes),'skinned':skinned,'height_m':round(h,2),'thigh_angle':ang}))
