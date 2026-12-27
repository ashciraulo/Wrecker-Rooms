"""Run from project root with blender -b --python art_src/sculpt.py.
Makes the hand tools and gloves. The growths come from growth.py, the Gullet from gullet.py and
the vehicles' growths from car_growth.py. All patterns are in metres, Y up."""
import bpy, random, os
from math import sin, cos, pi, tau, exp
from mathutils import Vector as V
from collections import defaultdict
random.seed(503)
R=random.uniform
out=os.path.abspath('assets/takeover')
bpy.ops.wm.read_factory_settings(use_empty=True)
geo=defaultdict(lambda:[[],[]])
stage=1
def put(mat,verts,faces):
    v,f=geo[stage,mat]
    n=len(v)
    v.extend((x,-z,y) for x,y,z in verts)
    f.extend(tuple(n+i for i in face) for face in faces)
def grid(mat,m,n,fn,closed=True):
    put(mat,[fn(i/m,j/n*tau) for i in range(m+1) for j in range(n)],
        [(i*n+j,i*n+(j+1)%n,(i+1)*n+(j+1)%n,(i+1)*n+j) for i in range(m) for j in range(n if closed else n-1)])
def bulb(mat,c,r,warp=.05,n=16):
    def ring(t,a):
        b=pi*(t-.5)
        w=cos(b)*(1+warp*(sin(5*a+3*t)+cos(3*a-7*t)))
        return V(c)+V((r[0]*w*cos(a),r[1]*sin(b),-r[2]*w*sin(a)))
    grid(mat,n//2,n,ring)
def tube(mat,path,r,n=9,res=3,rib=0):
    ps=list(map(V,path))
    if isinstance(r,(float,int)): r=[r]*len(ps)
    def sample(arr,i,t):
        a,b,c,d=(arr[max(0,min(len(arr)-1,j))] for j in range(i-1,i+3))
        return b+0.5*t*((c-a)+t*((2*a-5*b+4*c-d)+t*(3*(b-c)+d-a)))
    points=[sample(ps,i,k/res) for i in range(len(ps)-1) for k in range(res)]+[ps[-1]]
    radii=[sample(r,i,k/res) for i in range(len(ps)-1) for k in range(res)]+[r[-1]]
    rings=[]
    for i,p in enumerate(points):
        axis=(points[min(i+1,len(points)-1)]-points[max(i-1,0)]).normalized()
        if not i: side=axis.orthogonal().normalized()
        side=(side-axis*axis.dot(side)).normalized()
        rings.append((side,axis.cross(side)))
    def section(t,a):
        i=round(t*(len(points)-1))
        u,v=rings[i]
        return points[i]+(u*cos(a)+v*sin(a))*max(.0001,radii[i])*(1+rib*(sin(6*a+9*t)+.6*cos(i*2.7)))
    grid(mat,len(points)-1,n,section)
def save(name,tool=False):
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    for (k,mat),(v,f) in geo.items():
        mesh=bpy.data.meshes.new(mat)
        mesh.from_pydata(v,[],f)
        mesh.update()
        ob=bpy.data.objects.new('S%d_%s'%(k,mat),mesh)
        bpy.context.collection.objects.link(ob)
        mesh.materials.append(bpy.data.materials.get(mat) or bpy.data.materials.new(mat))
        for p in mesh.polygons: p.use_smooth=not tool or mat in ['hide','cord']
        if tool and mat not in ['hide','cord','mark']:
            bevel=ob.modifiers.new('Milled edges','BEVEL')
            bevel.width=.0014
            bevel.segments=2
            bevel.angle_limit=.58
            bevel.harden_normals=True
    bpy.ops.export_scene.gltf(filepath=os.path.join(out,name+'.glb'),export_apply=True,export_format='GLB',export_yup=True,export_texcoords=False)
    geo.clear()

# Hand tools. In local coordinates the working end is forward (-Z).
stage=0
def stamp(mat,poly,thick,y=0):
    n=len(poly)
    put(mat,[(x,y+h,z) for h in [-thick/2,thick/2] for x,z in poly],
        [list(range(n)),list(reversed(range(n,2*n)))]+[(i,i+n,n+(i+1)%n,(i+1)%n) for i in range(n)])
def box(mat,c,s):
    x,y,z=c
    a,b,d=[v/2 for v in s]
    stamp(mat,[(x-a,z-d),(x+a,z-d),(x+a,z+d),(x-a,z+d)],b*2,y)
def lathe(mat,center,profile,n=28,yaxis=False):
    def v(h,r,a):
        return V(center)+V((r*cos(a),h if yaxis else r*sin(a),-r*sin(a) if yaxis else h))
    put(mat,[v(h,r,j*tau/n) for h,r in profile for j in range(n)],
        [(i*n+j,i*n+(j+1)%n,(i+1)*n+(j+1)%n,(i+1)*n+j) for i in range(len(profile)-1) for j in range(n)])
def drum(mat,c,r,l,n=24,yaxis=False):
    h=l/2
    lathe(mat,c,[(-h,0),(-h,r),(h,r),(h,0)],n,yaxis)
def glove(gun=False):
    # Palm faces the grip. Fingers wrap from the outer hand to the palm,
    # thumb crosses the index, wrist exits down and towards the camera.
    def local(x,y,z):
        if gun: return (x,z-.099,.033-y)
        return (x,y,.096+z)
    bulb('hide',local(.032,-.006,.002),(.038,.05,.059),.017,28)
    wrist=(.076,-.183,.12) if gun else (.088,-.073,.18)
    fore=(.157,-.265,.27) if gun else (.17,-.152,.31)
    tube('hide',[local(.041,-.012,.015),wrist,fore],[.049,.052,.071],22,5)
    for i in range(4):
        z=-.038+i*.025
        r=.0145-i*.0006
        points=[(.041,-.01),(.025,-.033),(-.008,-.036),(-.033,-.018),(-.034,.01),(-.015,.025),(-.004,.028)]
        if gun and i==3: points=[(.04,0),(.028,.035),(.013,.061),(-.013,.068),(-.03,.048),(-.024,.026)]
        tube('hide',[local(x,y,z) for x,y in points],[r*1.21]+[r]*(len(points)-2)+[.003],14,4)
        for j in [2,3]:
            x,y=points[j]
            tube('cord',[local(x-.011,y-.001,z-.008),local(x-.012,y-.006,z),local(x-.011,y-.001,z+.008)],.0012)
    thumb=[(.057,.005,.033),(.04,.036,.021),(.017,.044,-.005),(-.009,.043,-.023),(-.024,.03,-.031)]
    if gun: thumb=[(.045,-.01,-.02),(.038,-.036,-.011),(.008,-.045,.01),(-.02,-.038,.019),(-.032,-.018,.021)]
    tube('hide',[local(*v) for v in thumb],[.027,.024,.02,.017,.005],18,5)
    for t in [.025,.081,.124]:
        center=V(wrist).lerp(V(fore),t)
        v=(V(fore)-V(wrist)).normalized()
        tube('cord' if t!=.081 else 'rubber',[center-.005*v,center+.005*v],.058,24)
# Forged crescent with inset web, ground faces, stamped size and safety tape
outline=[(-.014,.145),(-.014,-.091),(-.022,-.12),(-.048,-.144),(-.053,-.17),(-.045,-.198),(-.036,-.201),(-.025,-.162),(.005,-.154),(.027,-.172),(.016,-.211),(.029,-.207),(.049,-.184),(.051,-.155),(.043,-.138),(.018,-.115),(.014,.14)]
stamp('steel',outline,.021)
stamp('oxide',[(-.009,.115),(-.009,-.095),(-.014,-.119),(.013,-.119),(.009,-.095),(.009,.115)],.0218)
for i in range(6):
    box('paint' if i not in [1,4] else 'rubber',(0,0,.021+i*.009),(.032,.024,.0086))
for x,z,w,l in [(-.004,-.085,.002,.013),(.003,-.09,.007,.002),(.006,-.084,.002,.012)]:
    box('mark',(x,.0112,z),(w,.0006,l))
glove()
save('spanner',True)
lathe('steel',(0,0,0),[(-.15,.019),(-.10,.014),(-.089,.011),(.028,.011),(.03,.02)],20)
lathe('rubber',(0,0,0),[(0,.016),(.01,.022),(.022,.019),(.105,.023),(.159,.021),(.166,.003)])
for i in range(16):
    drum('paint' if i in [0,1,6,12] else 'oxide',(0,0,.008+.009*i),.022,.004)
for mat,r,y,h,n in [('steel',.042,.0,.031,32),('oxide',.036,.017,.008,32),('steel',.024,.022,.005,36),('rubber',.019,.026,.006,24),('steel',.012,.03,.005,20),('steel',.022,-.034,.043,16),('oxide',.021,-.059,.01,12)]:
    drum(mat,(0,y,-.15),r,h,n,True)
for i in range(6):
    a=i*tau/6
    drum('steel',(.03*cos(a),.023,-.15+.03*sin(a)),.003,.005,6,True)
box('paint',(.007,.026,-.115),(.03,.009,.012))
glove()
save('ratchet',True)
lathe('paint',(0,0,0),[(-.128,.039),(-.099,.058),(-.054,.059),(-.044,.055),(.049,.057),(.068,.048),(.071,0)],32)
for mat,z,r,l,n in [('rubber',.066,.05,.018,32),('steel',.077,.042,.011,24),('oxide',.084,.034,.007,24),('rubber',.09,.024,.008,24),('paint',.095,.015,.006,12),('rubber',-.085,.061,.014,28),('steel',-.137,.044,.05,12),('oxide',-.172,.028,.04,12),('steel',-.212,.022,.052,16),('rubber',-.221,.023,.007,16)]:
    drum(mat,(0,0,z),r,l,n)
for i in range(8):
    a=tau*i/8
    drum('steel',(.039*cos(a),.039*sin(a),.084),.003,.004,6)
    drum('oxide',(.024*cos(a),.024*sin(a),.09),.003,.005,6)
    drum('rubber',(0,0,-.028+.008*i),.058,.003,32)
box('oxide',(0,.057,.002),(.052,.007,.072))
for i in range(8):
    box('mark',(0,.061,.021-.005*i),(.037 if i%3 else .023,.001,.002))
box('rubber',(0,-.1,.034),(.045,.14,.058))
box('paint',(0,-.166,.034),(.063,.036,.084))
box('steel',(0,-.062,-.01),(.024,.029,.023))
glove(True)
save('impact',True)
