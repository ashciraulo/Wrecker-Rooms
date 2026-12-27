"""Blender finishing pass: contiguous volume, rest-space texture coordinates and soft rig."""
import bpy, bmesh
from mathutils import noise, Vector

def finish(geo, path):
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    objects = []
    skin = bmesh.new()
    for (_,material),(v,f) in geo.items():
        if material in ('bruise','muscle','sinew','bone'):
            mesh=bpy.data.meshes.new('volume')
            mesh.from_pydata(v,[],f)
            skin.from_mesh(mesh)
            bpy.data.meshes.remove(mesh)
        else:
            mesh=bpy.data.meshes.new(material)
            mesh.from_pydata(v,[],f)
            objects.append(mesh)
    geo.clear()
    bmesh.ops.remove_doubles(skin,verts=list(skin.verts),dist=.00005)
    bmesh.ops.holes_fill(skin,edges=[e for e in skin.edges if e.is_boundary],sides=0)
    bmesh.ops.recalc_face_normals(skin,faces=list(skin.faces))
    mesh=bpy.data.meshes.new('hide')
    skin.to_mesh(mesh)
    skin.free()
    body=bpy.data.objects.new('hide',mesh)
    scene=bpy.context.collection
    scene.objects.link(body)
    bpy.context.view_layer.objects.active=body
    body.select_set(True)
    mesh.remesh_voxel_size=.007
    mesh.use_remesh_preserve_volume=True
    bpy.ops.object.voxel_remesh()
    # Keep the principal connected volume only, including the webs between fingers.
    bm=bmesh.new()
    bm.from_mesh(body.data)
    seed=min(bm.verts,key=lambda v:(v.co-Vector((0,.2,1.5))).length_squared)
    part={seed}
    stack=[seed]
    while stack:
        current=stack.pop()
        for edge in current.link_edges:
            neighbor=edge.other_vert(current)
            if neighbor not in part:
                part.add(neighbor)
                stack.append(neighbor)
    print('Joined hide',len(part),'of',len(bm.verts))
    bmesh.ops.delete(bm,geom=[v for v in bm.verts if v not in part],context='VERTS')
    bm.to_mesh(body.data)
    bm.free()
    for kind in ['SMOOTH','DECIMATE']:
        mod=body.modifiers.new(kind,kind)
        if kind=='SMOOTH':
            mod.factor=.78
            mod.iterations=8
        else:
            mod.ratio=.24
        bpy.ops.object.modifier_apply(modifier=kind)
    normals=[v.normal.copy() for v in body.data.vertices]
    for v,normal in zip(body.data.vertices,normals):
        p=v.co
        v.co+=normal*(.006*noise.noise(p*19)+.003*noise.noise(p*65))
    meshes=[body]
    for mesh in objects:
        obj=bpy.data.objects.new(mesh.name,mesh)
        scene.objects.link(obj)
        meshes.append(obj)
    bones=bpy.data.armatures.new('Gullet')
    rig=bpy.data.objects.new('GulletRig',bones)
    scene.objects.link(rig)
    bpy.context.view_layer.objects.active=rig
    bpy.ops.object.mode_set(mode='EDIT')
    def bone(name,x,y,z,parent=None):
        b=bones.edit_bones.new(name)
        b.head=(x,-z,y)
        b.tail=(x,-z,y+.1)
        if parent:
            b.parent=bones.edit_bones[parent]
    bone('pelvis',0,1.06,0)
    bone('spine',0,1.23,0,'pelvis')
    bone('throat',0,1.79,-.05,'spine')
    for s,side in [(-1,'L'),(1,'R')]:
        bone('arm'+side,s*.38,1.71,.01,'spine')
        bone('elbow'+side,s*.487,1.25,.058,'arm'+side)
        bone('wrist'+side,s*.44,.89,-.153,'elbow'+side)
        bone('leg'+side,s*.142,1.074,0,'pelvis')
        bone('knee'+side,s*.196,.574,-.087,'leg'+side)
        bone('heel'+side,s*.235,.103,.02,'knee'+side)
    bpy.ops.object.mode_set(mode='OBJECT')
    def smooth(a,b,x):
        t=max(0,min(1,(x-a)/(b-a)))
        return t*t*(3-2*t)
    def weights(x,y,z):
        side='L' if x<0 else 'R'
        x=abs(x)
        if x>.32 and y<1.82 and y>.46:
            arm=smooth(.318,.442,x)*smooth(1.84,1.62,y) if y>1.44 else 1
            elbow=smooth(1.35,1.16,y)
            wrist=smooth(.95,.825,y)
            return {'spine':1-arm,'arm'+side:arm-elbow,'elbow'+side:elbow-wrist,'wrist'+side:wrist}
        if y<1.21:
            leg=smooth(1.2,.938,y)*smooth(.003,.109,x)
            knee=smooth(.68,.48,y)
            heel=smooth(.17,.07,y)
            return {'pelvis':1-leg,'leg'+side:leg-knee,'knee'+side:knee-heel,'heel'+side:heel}
        head=smooth(1.73,1.92,y)*smooth(.416,.218,x)
        torso=smooth(1.21,1.45,y)
        return {'pelvis':1-torso,'spine':torso-head,'throat':head}
    for ob in meshes:
        ob.data.materials.append(bpy.data.materials.new('gullet_'+ob.name))
        for p in ob.data.polygons:
            p.use_smooth=True
        # UV and UV2 carry bind-space XYZ so pores follow the skin through every pose.
        uv=ob.data.uv_layers.new(name='restXY')
        aux=ob.data.uv_layers.new(name='restZ')
        for loop in ob.data.loops:
            x,d,y=ob.data.vertices[loop.vertex_index].co
            uv.data[loop.index].uv=(x+.5,y*.35)
            aux.data[loop.index].uv=(-d+.5,0)
        groups={b.name:ob.vertex_groups.new(name=b.name) for b in bones.bones}
        for v in ob.data.vertices:
            x,d,y=v.co
            for name,w in weights(x,y,-d).items():
                if w>0: groups[name].add([v.index],w,'REPLACE')
        ob.parent=rig
        ob.modifiers.new('Skin','ARMATURE').object=rig
        print(ob.name,len(ob.data.vertices))
    bpy.ops.export_scene.gltf(filepath=path,export_format='GLB',export_yup=True,
        export_skins=True,export_animations=False,export_texcoords=True)
