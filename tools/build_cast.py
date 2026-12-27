"""Run from project root with blender -b -t 2 -P tools/build_cast.py.
Model in Godot metres. Each exported object has its own joint pivot.
"""
import bpy, bmesh, math, random, os
from mathutils import Vector as V
from math import sin, cos, pi
random.seed(758)
bpy.ops.wm.read_factory_settings(use_empty=True)
mats={}
def dye(name,rgb,glow=0,metal=0):
    c=tuple((n/255)**2.2 for n in bytes.fromhex(rgb))
    mat=bpy.data.materials.new(name)
    mat.use_nodes=True
    bs=mat.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value=(*c,1)
    bs.inputs['Roughness'].default_value=.83-.53*metal
    bs.inputs['Metallic'].default_value=metal
    bs.inputs['Emission Color'].default_value=(*c,1)
    bs.inputs['Emission Strength'].default_value=glow
    mats[name]=mat
    return name
ink=dye('Tar','201f20',.16)
blue=dye('Denim','363937',.13)
brass=dye('Oxide','91603c',.16,.58)
steel=dye('Pewter','887f6e',.25,.7)
coat=dye('Verdigris','79a09a',.48)
fold=dye('Oil','3d5752',.38)
pale=dye('Porcelain','d1c59c',.64)
orange=dye('Canvas','b65519',.45)
safety=dye('Tape','ffcf62',1.35)
red=dye('Alarm','ff3e0b',4)
ice=dye('Fluorescent','75f9ee',2)
skin=dye('Wax','9a7460',.14)
knuckle=dye('Bruise','705047',.1)
nail=dye('Horn','534039',.18)
leather=dye('Upholstery','643e2a',.16)
vein=dye('Vein','5a5447',.17)
def xyz(p):
    return (p[0],-p[2],p[1])
verts=[]; faces=[]; slots=[]
def surface(rings,mat):
    a=len(verts); n=len(rings[0])
    for r in rings: verts.extend(r)
    for i in range(len(rings)-1):
        for j in range(n):
            v=a+n*i+j; w=a+n*i+(j+1)%n
            faces.append((v,w,w+n,v+n));slots.append(mat)
    for base in [a,a+n*(len(rings)-1)]:
        faces.append(tuple(range(base,base+n))); slots.append(mat)
def profile(rows,m,n=16,wrinkle=0):
    # Sections (height, half-width, half-depth, horizontal offset, depth).
    rings=[]
    for i,(y,w,d,x,z) in enumerate(rows):
        r=[]
        for j in range(n):
            t=2*pi*j/n
            k=1+wrinkle*(.7*sin(t*5+i*.7)+.3*sin(7*t-i))
            r.append(V((x+w*cos(t)*k,y+wrinkle*.13*sin(3*t+i),z+d*sin(t)*k)))
        rings.append(r)
    surface(rings,m)
def pipe(rows,m,n=9):
    # Parallel sections along a bent digit, seam or cable.
    rings=[]
    for i,row in enumerate(rows):
        p=V(row[:3]); d=(V(rows[min(i+1,len(rows)-1)][:3])-V(rows[max(i-1,0)][:3])).normalized()
        if not i: u=V((1,0,0)) if abs(d.x)<.92 else V((0,0,1))
        v=d.cross(u).normalized();u=v.cross(d).normalized()
        rings.append([p+row[3]*cos(2*pi*j/n)*u+row[-1]*sin(2*pi*j/n)*v for j in range(n)])
    surface(rings,m)
def panel(outline,m,t=.008):
    surface([[V((x,y,z+k)) for x,y,z in outline] for k in (0,t)],m)
def rect(x,y,z,w,h,m,t=.009):
    panel([(x-w/2,y-h/2,z),(x+w/2,y-h/2,z),(x+w/2,y+h/2,z),(x-w/2,y+h/2,z)],m,t)
def disk(x,y,z,r,m,depth=.014):
    pipe([(x,y,z,r),(x,y,z+depth,r)],m,24)
def finish(name,pivot=(0,0,0)):
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata([xyz(v-V(pivot)) for v in verts],[],faces)
    keys=list(dict.fromkeys(slots))
    for k in keys: mesh.materials.append(mats[k])
    for p,k in zip(mesh.polygons,slots): p.material_index=keys.index(k)
    bm=bmesh.new();bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:])
    bmesh.ops.triangulate(bm,faces=bm.faces[:])
    bm.to_mesh(mesh);bm.free();mesh.update()
    # Baked edge wear and irregular stains survive Godot's tiny render size.
    attr=mesh.color_attributes.new(name='Weathering',type='FLOAT_COLOR',domain='POINT')
    for v in mesh.vertices:
        x,z,y=v.co
        k=min(1,.78+.09*sin(41*x+sin(y*14)*6)+.07*cos(83*z+29*y)+random.uniform(-.14,.14))
        attr.data[v.index].color=(k,k*.96,k*.9,1)
    mesh.color_attributes.active_color=attr
    obj=bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(obj)
    obj.location=xyz(pivot)
    verts.clear();faces.clear();slots.clear()
def export(name):
    bpy.ops.export_scene.gltf(filepath=os.path.abspath('assets/models/'+name+'.glb'),export_format='GLB',export_yup=True,export_vertex_color='ACTIVE')
    for obj in list(bpy.context.scene.objects): bpy.data.objects.remove(obj,do_unlink=True)
def boot(s,x):
    profile([(0,.094,.169,x,-.047),(.04,.099,.174,x,-.047),(.07,.096,.166,x,-.047)],ink)
    profile([(.056,.098,.163,x,-.045),(.11,.094,.165,x,-.045),(.144,.086,.12,x,-.01),(.215,.071,.079,x,.017)],blue)
    for i in range(4):rect(x,.116+i*.018,-.159+i*.018,.104,.011,steel)
def legs(tall):
    for s in (-1,1):
        x=(.117 if tall else .105)*s
        h=1.09 if tall else .92
        boot(s,x)
        profile([(y*h,w,w*1.09,x+a*s,z if tall else z*.22) for y,w,a,z in [
            (.12,.075,0,.01),(.16,.094,0,.012),(.2,.072,0,.02),(.24,.084,0,.015),
            (.37,.079,.019,-.012),(.48,.066,.031,-.085),(.51,.088,.035,-.086),
            (.54,.072,.031,-.072),(.7,.09,.006,-.023),(.94,.111,-.014,.02),(1.08,.1,-.018,.01)]],blue if tall else ink,14,.085)
        if tall:
            profile([(.26,.087,.092,x,.012),(.293,.087,.092,x,.006)],safety)
            rect(x+s*.035,.55,-.187,.106,.144,ink,.052)
            finish('LegL' if s<0 else 'LegR',(x,h,0))
def claws(x,y,z,s):
    profile([(y,.058,.047,x,z),(y-.076,.076,.043,x,z-.02),(y-.136,.066,.036,x,z-.03)],knuckle)
    for j in range(4):
        a=x+(j-1.5)*.032*s
        l=y-.3-abs(j-1.4)*.024
        pipe([(a,y-.11,z-.028,.019),(a+.013*s,y-.18,z-.06,.016),(a+.025*s,l+.04,z-.088,.014),(a+.015*s,l,z-.125,.01),(a-.012*s,l-.04,z-.154,.002)],skin)
    pipe([(x-s*.044,y-.05,z,.028),(x-s*.089,y-.114,z-.082,.019),(x-s*.084,y-.184,z-.15,.005)],knuckle)
def overtime():
    legs(True)
    profile([(1,.18,.14,0,0),(1.18,.16,.117,.015,.02),(1.29,.13,.11,.03,.015),(1.55,.216,.154,0,-.024),(1.78,.323,.202,0,-.082),(1.89,.245,.186,.01,-.119),(1.96,.094,.1,.02,-.2)],blue,20,.06)
    for s in (-1,1):
        x=s*.3
        profile([(1.86,.057,.088,x*.8,-.118),(1.8,.126,.144,x,-.09),(1.63,.112,.138,x*1.16,-.043),(1.52,.09,.104,x*1.25,-.022),(1.49,.111,.12,x*1.26,-.016),(1.43,.098,.125,x*1.29,-.01),(1.26,.071,.087,x*1.4,.04),(1.22,.093,.085,x*1.42,.032),(1.17,.076,.073,x*1.43,0),(.87,.073,.074,x*1.39,-.119),(.67,.051,.062,x*1.34,-.185)],blue,14,.08)
        profile([(1.48,.117,.132,x*1.26,-.021),(1.44,.118,.13,x*1.29,-.012)],safety)
        profile([(.72,.073,.069,x*1.34,-.173),(.652,.072,.072,x*1.34,-.19)],brass)
        claws(x*1.34,.668,-.2,s)
        finish('ArmL' if s<0 else 'ArmR',(x,1.76,-.091))
        panel([(s*x,y,z) for x,y,z in [(.16,1.86,-.265),(.289,1.8,-.196),(.21,1.51,-.148),(.195,1.31,-.088),(.21,1.03,-.111),(.087,1.082,-.19),(.025,1.02,-.18),(.041,1.59,-.247)]],orange,.043)
        for y,z in [(1.19,-.191),(1.29,-.178)]:
            panel([(.039*s,y,z),(.204*s,y-.03,z+.074),(.204*s,y,z+.074),(.039*s,y+.034,z)],safety)
        pipe([(.187*s,1.836,-.276,.023),(.14*s,1.62,-.237,.026),(.13*s,1.32,-.154,.02)],safety,6)
        pipe([(.29*s,1.76,-.19,.024),(.245*s,1.935,-.087,.02),(.089*s,2.07,-.205,.022)],brass)
    for i in range(7):rect(.004,1.38+i*.048,-.18-i*.014,.091,.021,steel)
    # A time clock bolted over the hood, with exposed teeth and a stopped dial.
    profile([(1.81,.085,.114,.017,-.21),(1.94,.14,.148,.025,-.278),(2.175,.155,.161,.042,-.291),(2.25,.12,.134,.044,-.299),(2.276,.069,.093,.046,-.298)],ink)
    x=.038
    disk(x,2.12,-.481,.175,brass,.147)
    disk(x,2.12,-.496,.148,ink)
    disk(x,2.12,-.501,.124,pale)
    for i in range(24):
        a=i*pi/12
        pipe([(x+r*sin(a),2.12+r*cos(a),-.506,.005) for r in (.088 if i%2==0 else .105,.119)],ink,5)
    for a,r in [(pi*1.325,.068),(-pi/15,.102)]:
        pipe([(x,2.12,-.511,.012),(x+sin(a)*r,2.12+cos(a)*r,-.512,.004)],ink)
    disk(x,2.12,-.525,.016,red)
    rect(x,1.953,-.467,.229,.132,ink,.116)
    rect(x,1.971,-.488,.21,.024,red)
    for i in range(10):
        a=x-.096+.021*i
        panel([(a,1.952,-.486),(a+.016,1.952,-.486),(a+.008,1.892+random.random()*.024,-.491)],steel)
    finish('PunchClock')
    export('overtime')
overtime()
