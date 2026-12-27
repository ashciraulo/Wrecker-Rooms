extends Node3D

const INK = "182429"
const RUBBER = "15191d"
const METAL = "a0afb1"
const CREAM = "e4d7b6"
const YELLOW = "ffb21c"
const GREEN = "225557"
const GLASS = "21404b"
const LAMP = "fff3cb"
const Shift = preload("res://shift.gd")
var parts := {}
var shells := []
var shutters := []
var figure: Node3D
var materials := {}
var scale_display: Label3D
const PAINT = ["b83926","2c8292","e39930","688858"]

func material(hex):
	if not materials.has(hex):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(hex)
		m.roughness = .34 if hex in [METAL, GLASS] else .7
		m.metallic = .42 if hex == METAL else .08
		if hex in [LAMP,"ffbf24"]:
			m.emission_enabled = true
			m.emission = Color(hex)
			m.emission_energy_multiplier = 2 if hex==LAMP else .75
		materials[hex] = m
	return materials[hex]

func at(parent, node, pos):
	parent.add_child(node)
	node.position = pos
	return node

func box(parent, x,y,z, w,h,d, color):
	var node = at(parent, MeshInstance3D.new(), Vector3(x,y,z))
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w,h,d)
	node.mesh = mesh
	node.material_override = material(color)
	return node

func cylinder(parent,x,y,z,r,h,color,axis="y"):
	var node = at(parent, MeshInstance3D.new(), Vector3(x,y,z))
	var mesh := CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r
	mesh.height = h
	mesh.radial_segments = 24
	node.mesh = mesh
	node.material_override = material(color)
	if axis == "x":
		node.rotation.z = PI/2
	if axis == "z":
		node.rotation.x = PI/2
	return node

func shape(body,size,pos=Vector3.ZERO):
	var c = at(body,CollisionShape3D.new(),pos)
	c.shape = BoxShape3D.new()
	c.shape.size = size

func solid(parent,x,y,z,w,h,d,color,tag=""):
	var b = at(parent,StaticBody3D.new(),Vector3(x,y,z))
	shape(b,Vector3(w,h,d))
	box(b,0,0,0,w,h,d,color)
	if tag:
		b.set_meta("tag",tag)
	return b

func sign_text(parent,caption,x,y,z,size,colour=CREAM,angle=0):
	var t = at(parent,Label3D.new(),Vector3(x,y,z))
	t.text = caption
	t.font_size = 80
	t.pixel_size = size/80.0
	t.modulate = Color(colour)
	t.rotation.y = angle
	t.outline_size = 0
	return t

func build():
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("efdbad")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("f2dbbc")
	env.environment.ambient_light_energy = .38
	env.environment.fog_enabled = true
	env.environment.fog_density = .018
	env.environment.fog_light_color = Color("9c7043")
	env.environment.fog_light_energy = .6
	add_child(env)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.rotation_degrees = Vector3(-53,-32,0)
	sun.light_color = Color("ffe3b4")
	sun.light_energy = .54
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 32
	solid(self,0,-.1,0,12,.2,18,"656968")
	for z in range(-8,9,2):
		box(self,0,.001,z,12,.002,.012,"414948")
	for x in range(-4,5,2):
		box(self,x,.001,0,.012,.002,18,"414948")
	for i in [-1,1]:
		var wall = solid(self,6.1*i,3,0,.2,6,18,CREAM)
		box(wall,-.11*i,-2,0,.03,2,18,GREEN)
		box(wall,-.11*i,-.84,0,.03,.09,18,YELLOW)
		for z in range(-8,9,4):
			box(self,5.85*i,3,z,.21,6,.2,INK)
			box(self,5.79*i,1,z,.25,2,.25,YELLOW)
			box(self,5.97*i,4,z+2,.08,1.4,3.6,LAMP)
			for a in range(1,8):
				box(self,5.9*i,4,z+a*.5,.07,1.5,.05,GREEN)
			box(self,5.9*i,4,z+2,.07,.06,4,GREEN)
		solid(self,0,3,9.1*i,12,6,.2,CREAM)
		var gate = solid(self,0,1.8,8.87*i,4.4,3.6,.22,INK,"door" if i==-1 else "entry")
		shutters.append(gate)
		for j in 18:
			box(gate,0,j*.2-1.7,-i*.115,4.3,.18,.04,"616d70")
		box(gate,0,-1.73,-i*.16,4.4,.14,.06,YELLOW)
		box(self,0,4,8.75*i,4.6,.68,.18,GREEN)
		sign_text(self,"02    FLEET SERVICE" if i==-1 else "01    RECEIVING",0,4,8.63*i,.31,CREAM,PI if i==1 else 0)
		for side in [-1,1]:
			box(self,side*2.3,1.8,i*8.72,.18,3.6,.32,INK)
			for j in 9:
				box(self,side*2.3,j*.4+.2,i*8.54,.18,.17,.04,YELLOW).rotation.z = .4
		var x = 2.95*i
		for side in [-1,1]:
			box(self,x+side*2.05,.006,0,.06,.01,6,YELLOW)
			box(self,x,.006,side*3,4.16,.01,.06,YELLOW)
			box(self,x+side*.67,.045,0,.4,.09,4.2,INK)
			box(self,x+side*.67,.092,0,.33,.01,4.2,"a5602d")
		box(self,x,3.4,-2.9,1.8,.7,.09,GREEN)
		sign_text(self,"BAY   A" if i==-1 else "BAY   B",x,3.4,-2.83,.35)
		for side in [-1,1]:
			box(self,x+.75*side,4.55,-2.9,.025,1.6,.025,INK)
		for z in [-5,0,5]:
			box(self,x,5,z,2.6,.14,.44,INK)
			box(self,x,4.92,z,2.48,.04,.37,LAMP)
			var light = at(self,OmniLight3D.new(),Vector3(x,4.6,z))
			light.omni_range = 7
			light.light_energy = 2.4
			light.light_color = Color("ffd08c")
	for z in range(-8,9,4):
		box(self,0,5.5,z,12,.3,.16,INK)
		for x in [-4,0,4]:
			box(self,x,5.94,z,2.6,.12,4,"6e7977")
		for x in [-2,2]:
			box(self,x,6,z,1.4,.08,4,LAMP).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for x in [-5.4,5.4]:
		cylinder(self,x,5.15,0,.08,18,"a54428","z")
		for z in [-6,6]:
			var chest = solid(self,x, .6,z,1,1.2,2,"962e21")
			box(chest,0,.62,0,1.04,.06,2.08,INK)
			for j in 5:
				box(chest,-.51*sign(x),j*.2-.4,0,.04,.04,1.75,METAL)
	stations()

func stations():
	var h = solid(self,0,.64,-5.95,2.45,1.28,1.45,YELLOW,"hopper")
	solid(self,0,1.73,-6.62,2.42,.94,.12,INK,"hopper")
	scale_display = sign_text(self,"$0",0,1.69,-6.546,.4,"9cffad")
	sign_text(self,"RECEIVING   /   01",0,2.035,-6.545,.11,YELLOW)
	box(h,0,.65,0,2.18,.04,1.22,INK)
	for side in [-1,1]:
		box(h,side*1.14,.69,0,.17,.14,1.46,YELLOW)
		box(h,0,.69,side*.68,2.42,.14,.12,YELLOW)
		sign_text(h,"PARTS   ▼",0,.09,side*.735,.26,INK,PI if side==-1 else 0)
	for j in 11:
		box(h,j*.21-1.06,-.4,.73,.11,.26,.02,INK).rotation.z = -.45
	var desk = solid(self,3,.55,-6,2.2,1.1,1.05,GREEN,"desk")
	box(desk,0,.56,0,2.25,.08,1.12,"be8854")
	solid(desk,0,1,0,1.94,.86,.16,INK,"desk")
	sign_text(desk,"TOOL STORE",0,1.14,.09,.19,YELLOW)
	sign_text(desk,"SPANNERS    /    TROLLEY    /    RATCHET",0,.87,.09,.077)
	for j in 4:
		box(desk,1.42,.12+j*.16,0,.5,.05,.8,METAL)
	var clock = solid(self,2.92,1.42,8.7,.54,.74,.42,GREEN,"clock")
	box(clock,0,.13,-.22,.4,.18,.03,LAMP)
	sign_text(clock,"07  :  00",0,.13,-.24,.09,INK,PI)
	box(clock,0,-.16,-.22,.35,.05,.03,INK)
	sign_text(self,"FLOOR CLEAR + INTAKE CLOSED\n= SHIFT COMPLETE",3.43,2.25,8.87,.135,INK,PI)
	figure = at(self,Node3D.new(),Vector3(-1.5,0,-8.25))
	for i in [-1,1]:
		box(figure,.14*i,.09,.06,.22,.17,.46,"090b0d")
		box(figure,.14*i,.77,0,.17,1.42,.18,"101417")
		box(figure,.36*i,1.45,0,.12,1.76,.14,"090b0d")
	box(figure,0,1.91,0,.62,1.24,.27,"090b0d")
	cylinder(figure,.09,2.72,.05,.17,.43,"090b0d").rotation.z = -.39
	figure.hide()

func populate(s):
	for car in shells:
		car.queue_free()
	shells.clear()
	parts.clear()
	for bay in 2:
		var base = (s.lot-1)*24+bay*12
		var car = at(self,Node3D.new(),Vector3(-2.95+5.9*bay,.1,0))
		shells.append(car)
		if s.count_car(base/12)==12:
			car.position.y = -1.84
			car.set_meta("lower",true)
		var paint = PAINT[base/12]
		solid(car,0,.39,0,1.52,.26,3.76,INK)
		solid(car,0,.72,-1.29,1.77,.42,1.02,paint)
		solid(car,0,.64,1.3,1.72,.26,1.02,INK)
		solid(car,0,.92,.75,1.68,.68,.08,INK)
		solid(car,0,1.56,-.49,1.68,.09,2.09,paint)
		solid(car,0,1.27,.68,1.62,.55,.06,GLASS).rotation.x = -.54
		for i in [-1,1]:
			box(car,.83*i,1.25,.68,.07,.65,.09,paint).rotation.x = -.54
			box(car,.83*i,1.27,-1.63,.09,.58,.08,paint).rotation.x = .41
			solid(car,.84*i,1.24,-1.14,.08,.56,.76,GLASS)
			box(car,.85*i,1.25,-.78,.1,.57,.11,INK)
			solid(car,.85*i,.86,1.31,.1,.26,1.01,paint)
			box(car,.4*i,.64,-.14,.56,.15,.65,"545254")
			box(car,.4*i,.92,-.46,.56,.64,.14,"545254").rotation.x = -.15
			box(car,.4*i,1.28,-.51,.32,.21,.13,INK)
			box(car,.63*i,.85,1.83,.4,.17,.08,LAMP)
			box(car,.71*i,.83,-1.82,.27,.19,.09,"da2915")
		box(car,0,.85,1.81,.81,.24,.08,RUBBER)
		for j in 3:
			box(car,0,.77+j*.07,1.856,.78,.018,.02,METAL)
		box(car,0,.86,1.88,.12,.12,.04,YELLOW).rotation.z = PI/4
		for idx in 12:
			var id = base+idx
			if id in s.bank or id in s.cargo:
				continue
			var b = at(car,StaticBody3D.new(),Vector3.ZERO)
			b.set_meta("id",id)
			parts[id] = b
			socket(b,idx,paint)
			if id in s.loose:
				release(id,true)

func socket(b,idx,paint):
	var side = 1 if idx%2==0 else -1
	if idx < 4:
		b.position = Vector3(side*.87,.36,1.23 if idx<2 else -1.25)
		shape(b,Vector3(.31,.72,.72))
		cylinder(b,0,0,0,.36,.26,RUBBER,"x")
		cylinder(b,.135*side,0,0,.237,.024,METAL,"x")
		cylinder(b,.15*side,0,0,.198,.02,INK,"x")
		for j in 6:
			box(b,.165*side,0,0,.02,.045,.41,METAL).rotation.x = j*PI/6
		cylinder(b,.18*side,0,0,.08,.04,"595f63","x")
	elif idx<6:
		b.position = Vector3(side*.87,1,-.01)
		shape(b,Vector3(.12,1.04,1.45))
		box(b,0,-.25,0,.11,.53,1.46,paint)
		box(b,0,.25,-.08,.05,.48,1.27,GLASS)
		for k in [-1,1]:
			box(b,0,.25,k*.65-.05,.08,.51,.06,paint)
		box(b,.062*side,-.098,-.5,.04,.05,.24,METAL)
		box(b,.062*side,-.33,0,.03,.065,1.46,INK)
		box(b,.13*side,.08,.57,.25,.11,.16,paint)
	elif idx==6:
		b.position = Vector3(0,1.025,1.34)
		shape(b,Vector3(1.72,.08,1.04))
		box(b,0,0,0,1.73,.08,1.04,paint)
		for i in [-1,1]:
			box(b,.58*i,.04,0,.045,.015,.94,paint)
	elif idx==7:
		b.position = Vector3(0,1.05,-1.81)
		shape(b,Vector3(1.54,.93,.12))
		box(b,0,-.25,0,1.41,.42,.1,paint)
		box(b,0,.21,.1,1.58,.57,.07,GLASS).rotation.x = .39
		box(b,0,-.14,-.07,.32,.06,.06,INK)
	elif idx<10:
		b.position = Vector3(0,.49,1.92*side)
		shape(b,Vector3(1.82,.33,.23))
		box(b,0,0,0,1.82,.33,.23,RUBBER)
		box(b,0,.11,side*.12,1.78,.04,.02,METAL)
		box(b,0,-.02,side*.13,.56,.17,.025,CREAM)
		sign_text(b,"WR • 047",0,-.02,side*.146,.108,INK,0 if side==1 else PI)
	elif idx==10:
		b.position = Vector3(-.56,.86,1.47)
		shape(b,Vector3(.38,.22,.43))
		box(b,0,0,0,.38,.21,.43,RUBBER)
		box(b,0,.1,0,.34,.03,.39,YELLOW)
		for i in [-1,1]:
			cylinder(b,.12*i,.12,.12,.035,.04,METAL if i==1 else "be2514")
	else:
		b.position = Vector3(.19,.86,1.33)
		shape(b,Vector3(.94,.23,.77))
		box(b,0,0,0,.94,.17,.77,"454b4e")
		for j in 7:
			box(b,j*.11-.33,.1,0,.07,.06,.63,METAL)

func tray(id):
	var slot = id%24
	return Vector3(-4.7+(slot%6)*.59,.48,-5.15-int(slot/6)*.69)

func model(id):
	var holder = Node3D.new()
	socket(holder,id%12,PAINT[id/12])
	holder.position = Vector3.ZERO
	for child in holder.get_children():
		if child is CollisionShape3D:
			child.free()
		elif child is Label3D:
			child.free()
	return holder

func release(id,restore=false,drop_at=null):
	var original = parts.get(id)
	var body = at(self,RigidBody3D.new(),tray(id))
	body.set_meta("loose",id)
	body.collision_layer = 2
	body.collision_mask = 3
	body.continuous_cd = true
	shape(body,Vector3(.46,.42,.46))
	var visual = model(id)
	body.add_child(visual)
	var factor = .34 if id%12 in [4,5,6,7,8,9] else .72
	visual.scale = Vector3.ONE*factor
	body.physics_material_override = PhysicsMaterial.new()
	body.physics_material_override.bounce = .36 if id%12<4 else .12
	if original is StaticBody3D:
		body.position = original.global_position
		original.collision_layer = 0
		original.hide()
		original.queue_free()
		if not restore:
			visual.scale = Vector3.ONE
			visual.create_tween().tween_property(visual,"scale",Vector3.ONE*factor,.32).set_trans(Tween.TRANS_QUAD)
	if restore:
		body.position = tray(id)
	elif drop_at != null:
		body.position = drop_at
	else:
		var delta = body.position-original.get_parent().position
		var dir = Vector3(sign(delta.x),0,0) if id%12 < 6 else Vector3(0,0,sign(delta.z))
		body.position += dir*.28+Vector3.UP*.17
		body.linear_velocity = dir*2.2+Vector3.UP*1.7
		body.angular_velocity = Vector3(2,1,3)
	parts[id] = body
	return body

func hand(cam,side,ratchet=false):
	var root = at(cam,Node3D.new(),Vector3(.266*side,-.235,-.46))
	var tool = at(root,Node3D.new(),Vector3.ZERO)
	tool.rotation.z = .33*side
	tool.rotation.x = -.43
	if ratchet:
		box(tool,0,.067,0,.036,.31,.027,METAL)
		box(tool,0,.014,0,.047,.24,.04,"c5331b")
		for i in 5:
			box(tool,0,.077+i*.012,0,.049,.005,.043,INK)
		cylinder(tool,0,.223,0,.05,.05,METAL,"z")
		cylinder(tool,0,.223,-.04,.031,.067,INK,"z")
		cylinder(tool,0,.223,.027,.027,.009,"b73b20","z")
	else:
		box(tool,0,.067,0,.034,.31,.018,METAL)
		box(tool,0,.13,.009,.018,.137,.003,"5b6d76")
		cylinder(tool,0,.215,0,.035,.021,METAL,"z")
		for i in [-1,1]:
			box(tool,.031*i,.244,0,.018,.055,.022,METAL).rotation.z = -.15*i
		cylinder(tool,0,-.094,0,.029,.019,METAL,"z")
	box(root,0,0,0,.096,.102,.082,"76432e")
	for j in 4:
		box(root,-.023*side,j*.021-.032,.041,.078,.019,.032,"ce8642")
	box(root,.03*side,.038,.04,.039,.064,.043,"ab622f").rotation.z = side*.5
	var arm = box(root,.061*side,-.082,.13,.122,.13,.33,GREEN)
	arm.rotation.y = side*.44
	arm.rotation.x = .48
	cylinder(root,.022*side,-.044,.047,.072,.043,YELLOW,"z").rotation.x = .48
	return root

func details():
	# Mark a recovery zone clear of both the hopper and the walking lane.
	for z in [-4.76,-7.57]:
		box(self,-3.23,.009,z,3.6,.012,.06,CREAM)
	for x in [-5.02,-1.44]:
		box(self,x,.009,-6.16,.06,.012,2.8,CREAM)
	var stencil = sign_text(self,"RECOVERY", -3.22,.017,-4.44,.32,CREAM)
	stencil.rotation.x = -PI/2
	for x in [-2.95,2.95]:
		var id = sign_text(self,"A   /   01" if x<0 else "B   /   02",x,.017,3.42,.35,CREAM)
		id.rotation.x = -PI/2
		for z in [-2.87,2.87]:
			for k in range(-4,5):
				box(self,x+.33*k,.012,z,.14,.008,.2,"d39d36").rotation.y = .45
	for i in [-1,1]:
		for z in [-6,6]:
			for j in 3:
				cylinder(self,5.36*i,1.39,z+.18*j,.068,.27,["ca422a",CREAM,GREEN][j])
				cylinder(self,5.36*i,1.54,z+.18*j,.04,.044,METAL)
		for j in 4:
			cylinder(self,5.45*i,.13+.25*j,4.48,.39,.25,RUBBER)
			cylinder(self,5.45*i,.13+.25*j,4.48,.23,.254,INK)
		solid(self,5.45*i,.51,4.48,.74,1,.74,RUBBER).visible = false
		for z in [-2,2]:
			box(self,5.87*i,1.42,z,.12,.42,.29,INK)
			box(self,5.8*i,1.48,z,.04,.13,.18,YELLOW)
			cylinder(self,5.85*i,2.27,z,.026,1.3,METAL)
		for z in [-7,-4,-1,2,5]:
			box(self,5.78*i,3.04,z,.09,.09,3,"a13a25")
	# Floor drain along the centre aisle.
	for j in range(-6,10):
		box(self,0,.008,j*.38,.22,.008,.37,INK)
		for k in 5:
			box(self,0,.015,j*.38+.074*k-.148,.23,.008,.022,"7f898b")
