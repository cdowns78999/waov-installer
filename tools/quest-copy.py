# Usage: blender -b --factory-startup -P quest-copy.py -- <pc.fbx> <quest.fbx> <outdir> <triangle_target e.g. 14500>
# Joins meshes, palette for flat colours, textured materials side by side in one atlas, decimates only the flat parts.
# DO NOT USE when face/decal materials rely on ALPHA (Quest shaders have no transparency): Club Luna 2026-12-02 broke the face. Bake decals onto skin first.
# WAOV Quest copy: join meshes, flat colours -> palette material, textured materials -> ONE side-by-side atlas material,
# decimate everything except textured (face) faces to a triangle target. Shape keys + armature kept.
import bpy, sys, json, bmesh
from mathutils import Vector
src,dst,outdir,target=sys.argv[sys.argv.index('--')+1:]; target=int(target)
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.fbx(filepath=src)
ms=[o for o in bpy.context.scene.objects if o.type=='MESH']
bpy.ops.object.select_all(action='DESELECT')
for o in ms: o.select_set(True)
bpy.context.view_layer.objects.active=ms[0]; bpy.ops.object.join(); ob=bpy.context.view_layer.objects.active; me=ob.data
def lin2srgb(c): return 12.92*c if c<=0.0031308 else 1.055*(c**(1/2.4))-0.055
def texof(m):
    if not m or not m.use_nodes: return None
    for n in m.node_tree.nodes:
        if n.type=='TEX_IMAGE' and n.image: return n.image
def colof(m):
    if m and m.use_nodes:
        for n in m.node_tree.nodes:
            if n.type=='BSDF_PRINCIPLED': return tuple(round(x,3) for x in tuple(n.inputs['Base Color'].default_value)[:3])
    return (1,1,1)
slots=[s.material for s in ob.material_slots]
texs=[]; cols=[]
for m in slots:
    t=texof(m)
    if t:
        if t not in texs: texs.append(t)
    else:
        c=colof(m)
        if c not in cols: cols.append(c)
G=8;CELL=8;W=G*CELL
pal=bpy.data.images.new('pal',W,W,alpha=False); px=[0.0]*(W*W*4)
for i,c in enumerate(cols):
    gx,gy=i%G,i//G
    for y in range(gy*CELL,(gy+1)*CELL):
        for x in range(gx*CELL,(gx+1)*CELL):
            k=(y*W+x)*4; px[k:k+4]=[lin2srgb(c[0]),lin2srgb(c[1]),lin2srgb(c[2]),1.0]
pal.pixels=px; pal.filepath_raw=outdir+'/quest_palette.png'; pal.file_format='PNG'; pal.save()
# face atlas: textures side by side
n=len(texs); fa=None
if n:
    hh=max(t.size[1] for t in texs); ww=sum(t.size[0] for t in texs)
    fa=bpy.data.images.new('fa',ww,hh,alpha=True); out=[0.0]*(ww*hh*4); xo=0; offs=[]
    for t in texs:
        tw,th=t.size; tp=list(t.pixels)
        for y in range(th):
            row=tp[y*tw*4:(y+1)*tw*4]; s=(y*ww+xo)*4; out[s:s+tw*4]=row
        offs.append((xo/ww,tw/ww,th/hh)); xo+=tw
    fa.pixels=out; fa.filepath_raw=outdir+'/quest_face_atlas.png'; fa.file_format='PNG'; fa.save()
def mk(name,path,alpha):
    m=bpy.data.materials.new(name); m.use_nodes=True; b=m.node_tree.nodes['Principled BSDF']; t=m.node_tree.nodes.new('ShaderNodeTexImage'); t.image=bpy.data.images.load(path)
    m.node_tree.links.new(t.outputs['Color'],b.inputs['Base Color'])
    if alpha: m.node_tree.links.new(t.outputs['Alpha'],b.inputs['Alpha'])
    else: t.interpolation='Closest'
    return m
mp=mk('WAOV_QuestPalette',outdir+'/quest_palette.png',False); mf=mk('WAOV_QuestFace',outdir+'/quest_face_atlas.png',True) if n else None
uv=me.uv_layers[0].data
face_polys=set()
for p in me.polygons:
    m=slots[p.material_index]; t=texof(m)
    if t:
        i=texs.index(t); xo,sw,sh=offs[i]
        for li in p.loop_indices: u,v=uv[li].uv; uv[li].uv=(xo+u*sw, v*sh)
        p.material_index=1; face_polys.add(p.index)
    else:
        c=colof(m); i=cols.index(c); u=((i%G)+0.5)/G; v=((i//G)+0.5)/G
        for li in p.loop_indices: uv[li].uv=(u,v)
        p.material_index=0
me.materials.clear(); me.materials.append(mp)
if mf: me.materials.append(mf)
me.calc_loop_triangles(); tot=len(me.loop_triangles)
facetris=sum(len(me.polygons[i].vertices)-2 for i in face_polys); rest=tot-facetris
ratio=max(0.05,min(1.0,(target-facetris)/rest))
bpy.ops.object.mode_set(mode='EDIT'); bm=bmesh.from_edit_mesh(me)
for f in bm.faces: f.select = f.material_index==0
bmesh.update_edit_mesh(me); bpy.ops.mesh.decimate(ratio=ratio)
bpy.ops.object.mode_set(mode='OBJECT')
bpy.ops.object.select_all(action='SELECT')
bpy.ops.export_scene.fbx(filepath=dst,apply_scale_options='FBX_SCALE_ALL',axis_forward='-Z',axis_up='Y',add_leaf_bones=False,bake_anim=False,mesh_smooth_type='FACE',use_mesh_modifiers=False)
print('QUEST '+json.dumps({'tris_before':tot,'face_tris':facetris,'ratio':round(ratio,3),'colours':len(cols),'textures':[t.name for t in texs]}))
