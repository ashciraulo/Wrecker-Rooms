"""Run from project root with blender -b --python art_src/sculpt.py.
All patterns are in metres in the workshop's Y-up coordinates."""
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
    if '--gullet-only' in __import__('sys').argv and name!='gullet':
        geo.clear()
        return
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

# Repulsive cords split into capillaries. Coordinates on a wall are mapped to the room here.
def wall(face,x,y,d):
    return [(x,y,-8+d),(-x,y,8-d),(-10+d,y,-x),(10-d,y,x)][face]
def root(face,x,y,dx,dy,w,depth=1,base=.01):
    a=R(0,6)
    path=[]
    for i in range(9):
        t=i/8
        f=sin(pi*t)*(.12*sin(10*t+a)+.08*cos(5*t))
        u=x+dx*t+dy*f
        v=y+dy*t-dx*f
        path.append(wall(face,u,v,base+w*(.76+.35*sin(11*t+a))))
        if depth and i in [2,4,6]:
            h=random.choice([-1,1])*.35
            root(face,u,v,dx*.22+dy*h,dy*.22-dx*h,w*.4,depth-1,base)
    tube('vein' if w<.047 else 'sinew',path,[w*(1-i/8)**.78+.001 for i in range(9)],7,2,.09)
# A clot lifting the hopper hood
for i in range(12):
    a=R(0,tau)
    root(1,6.5,2.94,cos(a)*R(.5,2.1),sin(a)*R(.5,1.8),R(.02,.063),1,.16)
for j in range(18):
    bulb('bruise',(R(-7.1,-6),R(2.87,3.16),7.79),(R(.07,.2),R(.1,.26),.15))
stage=2
for i in range(12):
    root(1,6.5,4.1,R(-7,3),R(-1.3,.8),R(.04,.14),2,.07)
for i in range(6):
    a=i*1.047
    tube('sinew',[(-6.5+.39*cos(a+t*.45),2.83+t*.27,7.55+.39*sin(a+t*.45)) for t in range(9)],R(.07,.13),10,4,.09)
# Ducts in the ceiling converging over the middle shutter
for i in range(17):
    stage=3+i%5
    x=R(-9.7,9.7)
    w=R(.07,.32)
    path=[(-6.5,4.47,7.48),(-5,4.65,6),(x*.7,4.9,3),(x,4.59,1),(x*.88,4.9,-2),(x*.56,4.55,-5),(x*.24,4.72,-7.42),(x*.15,3.45,-7.51)]
    tube('muscle' if i%3 else 'vein',path,[.08,w,w*.86,w,w*1.3,w,.24,.07],11,6,.12)
# Ovaries hanging from twisted vascular cords, split sacs with bead-like spawn
for j,(x,z,y) in enumerate([(-8,5,2.83),(-4,4.8,3.4),(7,4,2.96),(3,-1,3.45),(-3,-3,3.05),(8,-4,3.4),(-7,.2,3.12),(4,6,3.25)]):
    stage=3+j//2
    for i in range(7):
        a=tau*i/7
        tube('sinew',[(x+.17*cos(a+k),4.97-(4.97-y)*k/8,z+.17*sin(a+k)) for k in range(9)],R(.05,.136),8,3,.095)
    bulb('bruise',(x,y+.19,z),(.48,.71,.43),.11,26)
    for i in range(11):
        a=tau*i/11
        tube('muscle',[(x+cos(a+t*.43)*r,y+h,z+sin(a+t*.43)*r) for t,(r,h) in enumerate([(.14,1),(.39,.7),(.48,.3),(.43,-.15),(.23,-.45),(.12,-.6)])],[.07,.093,.082,.054,.034,.002],9,4,.09)
    for i in range(19):
        a=R(0,tau)
        r=R(.065,.167)
        bulb('spawn',(x+.34*cos(a),y+R(-.41,.04),z+.34*sin(a)),(r,r*1.4,r),.04,12)
    for i in range(4):
        tube('slime',[(x+R(-.2,.2),y-.31,z),(x,y-.62,z),(x,y-R(.7,1.04),z)],[.021,.009,.001],5)
# Corrugated membrane replaces the walls. Keep the clock, terminal and quota board readable.
for face in range(4):
    for section in range(4):
        stage=[6,7,5,6][face]+section%2
        extent=10 if face<2 else 8
        x0=-extent+section*extent*.5
        def skin(t,a):
            x=x0+extent*.5*t
            y=a/tau*5.14
            d=.22+.068*sin(x*5+sin(y*4))+.055*sin(y*8+x*3)+.047*cos(x*17+y*6+2*sin(3*x-y*2))
            if face==1 and y<3.37: d*=min(1,max(-.3,(abs(x)-8.04)*2+(y-3.37)*4))
            return wall(face,x,y,d)
        grid('lining',40,40,skin,False)
        for i in range(10):
            root(face,x0+R(0,extent*.5),R(3.5,5),R(-2,2),R(-4,-1) if face!=1 else R(-1.4,-.2),R(.054,.185),1,.24)
# Gills along the side walls and wet eyes between the folds
for face in [2,3]:
    for j in range(4):
        stage=4+j
        x=-6+4*j
        for k in range(8):
            u=x-1.66+k*.44
            tube('bone',[wall(face,u+.25*sin(t*5),4.98-t*4.83,.2+(.068 if face==3 and j==2 else .56)*sin(pi*t)**2) for t in [i/10 for i in range(11)]],[.08,.27,.24,.14,.1,.095,.11,.16,.21,.16,.015],10,3,.06)
        y=3.19 if face==3 and j==2 else R(1.6,3.1)
        for i in range(7):
            r=.46+i*.117
            tube('muscle' if i%2 else 'sinew',[wall(face,x+cos(a)*r*1.14,y+sin(a)*r*.74,.94-.064*i+.07*sin(4*a)) for a in [k*tau/28 for k in range(29)]],.123,9,2,.09)
        for mat,r,d in [('spawn',.47,.82),('amber',.30,1.07),('pupil',.24,1.16)]:
            bulb(mat,wall(face,x,y,d),(.19,r,r*(.24 if mat=='pupil' else 1)),.018,30)
# Arched rib cage over the three wrecking stations
for i in range(11):
    stage=5+i%4
    z=-7.1+i*1.36
    for sign in [-1,1]:
        path=[(sign*x,y,z+sin(x*1.21+i)*.3) for x,y in [(10,1.4),(9.25,2.67),(8.75,3.83),(7.1,4.18),(5.2,4.39),(3,4.07),(.16,4.51)]]
        tube('bone',path,[.11,.31,.24,.13,.16,.12,.035],11,6,.056)
        tube('vein',[(x,y-.115,z+.12) for x,y,z in path],.054,7,3,.09)
# The entire north wall becomes a jaw. Inner spirals turn into a recessed throat.
for f,(x,y,rx,ry) in enumerate([(0,2.54,2.69,1.98),(-6,2.7,1.68,1.53),(6,2.33,1.52,1.84)]):
    stage=8 if not f else 7
    def mouth(a,r,h):
        return (x+rx*cos(a)*r*(1+.052*sin(5*a+r)),y+ry*sin(a)*r*(1+.08*cos(3*a)),-7.57+h+.09*sin(a*5+r*6))
    bulb('void',(x,y,-7.55),(rx*.89,ry*.88,.13),.012,38)
    for k in range(11):
        r=.31+.089*k
        tube(['bruise','sinew','muscle'][k%3],[mouth(tau*j/66,r,.077*k+.093*sin(j*.83+k)) for j in range(67)],.08+.012*k,10,2,.104)
    for k in range(49):
        a=k*tau/49
        tube('muscle',[mouth(a,r,h) for r,h in [(1.47,.04),(1.31,.39),(1.12,.95),(.96,.78)]],[.018,.16,.114,.016],8,3,.1)
    for row,n in [(0,39),(1,28)]:
        for k in range(n):
            a=tau*(k+R(-.22,.22))/n
            r=.89-.21*row
            h=.79-.3*row
            w=R(.065,.147)*(1-.24*row)
            length=R(.14,.33)
            tube('enamel',[mouth(a,r+.045,h-.12),mouth(a,r,h+.045),mouth(a+.031,r-length*.5,h+.16),mouth(a+.11,r-length,h-.01)],[w*.73,w,w*.64,.002],10,5,.041)
    for k in range(15):
        a=R(0,tau)
        p=V(mouth(a,.91,.93))
        tube('slime',[p,p+V((0,-.19,.03)),p+V((0,-R(.31,1.38),.016))],[.021,.008,.001],5)
# Low capillaries branching out from the drain and the edges
for i in range(97):
    stage=4+i%5
    x,z=(0,2.4) if i%3==0 else (R(-10,10),random.choice([-7.9,7.9]))
    dx,dz=R(-8,8),R(-8,8)
    w=R(.016,.095)
    tube('vein' if i%2 else 'muscle',[(x+dx*k/10+.35*sin(k+i),.012,z+dz*k/10+.24*cos(k+i)) for k in range(11)],[w*(1-t/10)+.001 for t in range(11)],7,3,.1)
# Flexor bundles and translucent pustules crowd the equipment but leave its controls free.
for col,width in [(-8.9,1.4),(-4.05,1.64),(.27,.7),(3.95,1.72),(8.82,1.56)]:
    for k in range(10):
        stage=5+k%4
        x=col+width*(k/9-.5)
        r=R(.08,.165)*min(1,width)
        path=[(x+.16*sin(j*1.31+k*.32),j*.475,7.86+.08*sin(k*.43+j*1.7)) for j in range(11)]
        tube('muscle' if k%3 else 'sinew',path,[r*(1+.25*cos(i*1.6+k)) for i in range(11)],9,4,.116)
        if k%2:
            root(1,-x,2.73,R(-1,1),-2.8,.044,1,.27)
        for i in range(3):
            b=R(.04,.15)
            bulb('spawn' if i==1 else 'bruise',(x,1.93+.46*sin(k*.5)+R(-.39,.37),7.69),(b,b*1.4,b),.115,12)
# The hopper grows its own lining. The elliptical opening slopes toward the player.
stage=7
def lip(a,r,h):
    return (-6.5+cos(a)*r,1.12+.27*sin(a)*r+h,7.31+.69*sin(a)*r)
for j in range(13):
    ring=[lip(i*tau/48, .98-j*.032, .045*sin(i*.8+j)-max(0,j-5)*.066) for i in range(49)]
    tube('muscle' if j%2 else 'sinew',ring,.125,11,2,.1)
bulb('void',(-6.5,.73,7.31),(.78,.12,.5),0,30)
for k in range(35):
    a=k*tau/35
    start=lip(a,1,0)
    x,y,z=start
    tube('muscle' if k%3 else 'bruise',[(x+.05,.02,z),(x,.38,z-.02),(x-.03,y-.27,z),(x,y,z),lip(a,.88,.05)],[.1,.157,.128,.103,.06],11,4,.09)
    tube('enamel',[lip(a,.94,-.04),lip(a,.87,.12),lip(a+.04,.78,.16),lip(a+.081,R(.57,.73),.04)],[.065,.067,.038,.001],10,4,.03)
for k in range(18):
    x=R(-7.47,-5.53)
    tube('sinew' if k%2 else 'muscle',[(x,1,7.9),(x+.14,1.65,7.79),(x-.14,2.41,7.72),(x,2.77,7.33),(-6.5+(x+6.5)*.63,3.16,7.49)],[.14,.164,.15,.18,.091],10,5,.15)
save('anatomy')

# The Gullet. Fuse the forms and bind them in gullet.py before export.
stage=0
# Upright pelvis, pinched waist, flared thorax and a split jaw on a distinct neck.
bulb('bruise',(0,1.07,.015),(.264,.2,.18),.064,32)
tube('muscle',[(0,1.1,0),(0,1.29,0),(0,1.56,.023),(0,1.76,.018),(0,1.94,-.038)],
     [.18,.153,.234,.174,.104],24,6,.077)
bulb('bruise',(0,1.62,.02),(.35,.258,.185),.054,32)
bulb('muscle',(0,2.105,-.079),(.207,.266,.202),.094,30)
for side in [-1,1]:
    tube('bone',[(.06*side,1.69,-.21),(.225*side,1.79,-.145),(.39*side,1.735,.006)],[.016,.047,.062])
    for k in range(7):
        y=1.274+k*.065
        w=.181+.145*sin(.27+k*.36)
        tube('bone',[(0,y,.19),(side*w,y+.105,.045),(side*w*.86,y+.028,-.109),(side*.096,y-.012,-.208),(.035*side,y+.02,-.22)],[.046,.035,.025,.02,.003],10,5)
    for k in range(5):
        tube('sinew',[(.22*side,1.65,.07),((.235+.04*k)*side,1.85,.12),((.245+.057*k)*side,2,.11),((.21+.093*k)*side,R(2.04,2.32),.03)],[.064,.046,.021,.001],10,6,.11)
    for k in range(3):
        x=(.228-.011*k*k)*side
        y=2.044+.074*k+side*.013
        radius=[.024,.037,.019][k]
        bulb('muscle',(x,y,-.301),(.05,.052,.062),.12)
        bulb('amber',(x,y,-.352),(radius,radius*.8,.031),.02)
        bulb('pupil',(x,y,-.38),(.008,radius*.68,.008),0)
        tube('sinew',[(x-.038*side,y+.038,-.338),(x+.013*side,y+radius*.72,-.37),
                      (x+.043*side,y-.018,-.314),(.144*side,y-.116,-.168)],[.02,.012,.027,.043])
bulb('void',(0,2.05,-.255),(.17,.281,.083),.025,36)
def maw(a,r,h):
    return (.182*cos(a)*r,2.049+.299*sin(a)*r,-.313-h+.015*sin(a*3))
for i in range(6):
    tube('sinew' if i%2 else 'muscle',[maw(k*tau/40,.69+i*.08,.027*sin(k*.93+i)) for k in range(41)],.033,10,3,.16)
for n,r in [(28,1),(19,.74)]:
    for i in range(n):
        a=(i+.27*sin(i*17.3))*tau/n
        w=.021+.006*sin(i*4.2)
        reach=.071+.02*sin(i*1.73)
        tube('enamel',[maw(a,r,.008),maw(a,r-.09,reach),maw(a+.19*sin(i),r*R(.21,.72),.046)],[w,w*.64,.001],9,5)
for side in [-1,1]:
    stage=1 if side<0 else 3
    def limb(mat,path,width):
        tube(mat,[(side*x,y,z) for x,y,z in path],width,16,5,.07)
    limb('muscle',[(.142,1.074,0),(.17,.899,-.013),(.196,.574,-.087),(.21,.395,.02),(.235,.105,.02)],[.134,.142,.082,.093,.054])
    limb('sinew',[(.22,1.09,.01),(.266,.874,-.031),(.226,.591,-.135),(.235,.184,-.015)],[.032,.052,.034,.021])
    bulb('bone',(.196*side,.581,-.15),(.066,.081,.032))
    bulb('bruise',(.236*side,.083,-.045),(.086,.076,.164))
    for i in range(4):
        limb('bone',[(.212+i*.02,.098,-.065),(.178+i*.043,.062,-.18),(.163+i*.049,.023,-.27+i*.015)],[.034,.026,.001])
    stage+=1
    bulb('muscle',(.38*side,1.694,.01),(.143,.148,.139),.09,24)
    limb('sinew',[(.38,1.71,.01),(.453,1.534,.012),(.487,1.252,.058),(.476,1.145,-.023),(.44,.899,-.153)],[.094,.106,.061,.084,.039])
    limb('muscle',[(.427,1.713,-.046),(.455,1.48,-.074),(.469,1.269,.025),(.424,1.124,-.065),(.423,.865,-.169)],[.051,.055,.04,.036,.02])
    bulb('bruise',(.446*side,.836,-.179),(.057,.104,.085))
    limb('sinew',[(.436,.87,-.216),(.381,.789,-.277),(.35,.744,-.258)],[.037,.024,.004])
    for i in range(4):
        z=-.24+.04*i
        limb('bone',[(.449,.818,z),(.45+i*.011,.71,z-.014),(.403+i*.022,.6+.019*i,z),(.357+i*.018,.583+.019*i,z+.027)],[.027,.021,.013,.001])
# Slung trapezius, deep abdominal folds, collar webbing and dorsal column.
stage=0
for i in range(13):
    y=1.025+i*.067
    bulb('bone',(.023*sin(9*y),y,.165+.073*sin(4.5*(y-1))),(.052,.055,.073),.11)
for side in [-1,1]:
    limb('muscle',[(.063,2.14,.009),(.136,1.899,.012),(.322,1.759,.031),(.426,1.681,.009)],
        [.145,.116,.119,.091])
    limb('sinew',[(.118,1.157,.009),(.178,1.355,.004),(.275,1.532,-.032),(.38,1.688,.059)],
        [.066,.067,.096,.085])
    for i in range(4):
        y=1.097+i*.076
        limb('muscle',[(.167,y+.067,-.035),(.108,y,-.136),(.034,y-.022,-.167)],[.049,.058,.032])
    for i in range(6):
        # Long fascial folds join the collar to the jaw.
        limb('sinew',[(.093+i*.023,2.08,-.138),(.115+i*.024,1.863,-.128+i*.024),
             (.167+i*.035,1.74,-.153+i*.025),(.047+i*.035,1.57,-.174+i*.018)],
             [.04,.037,.034,.024])
    for i in range(5):
        x=.215+i*.045
        h=2.28-i*.06+.08*side
        limb('muscle',[(x*.7,1.73,.082),(x,1.84,.093),(x+.03,h-.095,.184),(x+.055,h,.21)],
            [.096,.052,.026,.003])
    # Tendons over the backs of the hands, scabbed knuckles and hooked nails.
    for i in range(4):
        z=-.24+.04*i
        limb('sinew',[(.459,.965,-.139),(.486,.817,z),(.45+i*.011,.71,z-.014)],[.021,.025,.02])
        limb('enamel',[(.413+i*.022,.632+.019*i,z),(.386+i*.021,.58+.019*i,z+.01),(.323+i*.023,.542+.019*i,z+.055)],[.019,.014,.001])
    for i in range(42):
        y=R(1.39,1.83)
        x=R(.28,.445)
        size=R(.015,.047)
        bulb('muscle',(x*side,y,.02+R(.006,.073)),(size*.91,size,size*.94),.17,10)
    for i in range(9):
        z=R(-.057,.13)
        y=R(1.55,1.77)
        x=R(.367,.473)
        limb('sinew',[(x,y,z),(x+.014,y-.114,z+.03),(x+.012,y-R(.15,.32),z+.061)],[.03,.015,.002])
# Teeth erupt from uneven sockets. Thin wet strands bridge the lower maw.
for i in range(34):
    a=tau*i/34
    bulb('muscle',maw(a,1.,.01),(.036,.034,.044),.13,14)
for i in range(10):
    a=R(.55,2.6)
    x,y,z=maw(a,.74,.055)
    tube('slime',[(x,y,z),(x*.89,y-.12,z+.016),maw(-a,.74,.048)],[.008,.0015,.004],6)
import sys
sys.path.insert(0,os.path.abspath('art_src'))
from gullet import finish
finish(geo, os.path.join(out,'gullet.glb'))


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
