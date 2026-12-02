# Usage: blender -b --factory-startup -P palette-atlas.py -- <src.fbx> <dst.fbx> <palette.png> <target_height_m or 0> <decimate_ratio 1.0=none>
# Proven 2026-12-02 on Bee Guy: 19 flat-colour materials -> 1, look identical, 19 shape keys + 21 bones kept. Only for FLAT colour materials (no textures).
# WAOV palette atlas: flat-colour materials -> ONE material + palette PNG (lossless for flat colours). Shape keys + armature kept.
import bpy, sys, os, json
args=sys.argv[sys.argv.index('--')+1:]; src,dst,png,target_h,decim=args[0],args[1],args[2],float(args[3]),float(args[4])
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.fbx(filepath=src)
meshes=[o for o in bpy.context.scene.objects if o.type=='MESH']
def lin2srgb(c): return 12.92*c if c<=0.0031308 else 1.055*(c**(1/2.4))-0.055
cols=[]; info={}
for o in meshes:
    for s in o.material_slots:
        m=s.material; c=(1,1,1,1); em=0
        if m and m.use_nodes:
            for n in m.node_tree.nodes:
                if n.type=='BSDF_PRINCIPLED':
                    c=tuple(n.inputs['Base Color'].default_value)
                    try: em=n.inputs['Emission Strength'].default_value
                    except: pass
        key=tuple(round(x,3) for x in c[:3])
        if key not in cols: cols.append(key)
        info[m.name if m else 'none']={'col':key,'emission':em}
G=8; CELL=8; W=G*CELL
img=bpy.data.images.new('palette',W,W,alpha=False); px=[0.0]*(W*W*4)
for i,c in enumerate(cols):
    gx,gy=i%G,i//G
    for y in range(gy*CELL,(gy+1)*CELL):
        for x in range(gx*CELL,(gx+1)*CELL):
            k=(y*W+x)*4; px[k:k+4]=[lin2srgb(c[0]),lin2srgb(c[1]),lin2srgb(c[2]),1.0]
img.pixels=px; img.filepath_raw=png; img.file_format='PNG'; img.save()
mat=bpy.data.materials.new('WAOV_Palette'); mat.use_nodes=True
bs=mat.node_tree.nodes['Principled BSDF']; tx=mat.node_tree.nodes.new('ShaderNodeTexImage'); tx.image=bpy.data.images.load(png); tx.interpolation='Closest'
mat.node_tree.links.new(tx.outputs['Color'],bs.inputs['Base Color']); bs.inputs['Roughness'].default_value=0.6
for o in meshes:
    me=o.data; slotcol=[tuple(round(x,3) for x in (tuple(s.material.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value)[:3] if s.material and s.material.use_nodes and 'Principled BSDF' in s.material.node_tree.nodes else (1,1,1))) for s in o.material_slots]
    uv=me.uv_layers[0].data if me.uv_layers else me.uv_layers.new(name='UVMap').data
    for p in me.polygons:
        c=slotcol[p.material_index] if p.material_index<len(slotcol) else cols[0]
        i=cols.index(c) if c in cols else 0; u=((i%G)+0.5)/G; v=((i//G)+0.5)/G
        for li in p.loop_indices: uv[li].uv=(u,v)
        p.material_index=0
    o.data.materials.clear(); o.data.materials.append(mat)
if decim<0.999:
    for o in meshes:
        bpy.context.view_layer.objects.active=o; o.select_set(True)
        bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
        bpy.ops.mesh.decimate(ratio=decim, use_symmetry=True, symmetry_axis='X')
        bpy.ops.object.mode_set(mode='OBJECT'); o.select_set(False)
# height
zs=[(o.matrix_world @ __import__('mathutils').Vector(c)).z for o in meshes for c in o.bound_box]; h=max(zs)-min(zs)
k=target_h/h if target_h>0 else 1.0
roots=[o for o in bpy.context.scene.objects if o.parent is None]
if abs(k-1)>0.01:
    for r in roots: r.scale=r.scale*k
    bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.export_scene.fbx(filepath=dst,use_selection=False,apply_scale_options='FBX_SCALE_ALL',axis_forward='-Z',axis_up='Y',add_leaf_bones=False,bake_anim=False,mesh_smooth_type='FACE',use_mesh_modifiers=False,path_mode='COPY',embed_textures=False)
print('PALETTE '+json.dumps({'colours':len(cols),'scale':round(k,3),'old_h':round(h,2),'info':len(info)}))
