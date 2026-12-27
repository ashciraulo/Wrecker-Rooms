extends RefCounted

# Local mounting faces, in metres. Index order is stable across saves.
static func mounts(part: int) -> Array:
	var points := []
	var side := 1 if part%2==0 else -1
	if part < 4:
		for y in [-.094,.094]:
			for z in [-.094,.094]:
				points.append(Vector3(.178*side,y,z))
	elif part < 6:
		for y in [-.095,-.41]:
			points.append(Vector3(.061*side,y,.56))
	elif part == 6:
		for x in [-.63,.63]:
			points.append(Vector3(x,.045,-.32))
	elif part == 7:
		for x in [-.55,.55]:
			points.append(Vector3(x,-.2,-.055))
	elif part < 10:
		for x in [-.75,-.39,.39,.75]:
			points.append(Vector3(x,0,.12*side))
	elif part == 10:
		for x in [-.11,.11]:
			points.append(Vector3(x,.12,-.09))
	else:
		for x in [-.35,-.12,.12,.35]:
			for z in [-.23,.23]:
				points.append(Vector3(x,.135,z))
	return points

static func normal(part: int) -> Vector3:
	var side := 1 if part%2==0 else -1
	if part < 6:
		return Vector3.RIGHT*side
	if part in [7,8,9]:
		return Vector3.BACK*side
	return Vector3.UP

var heads := {}
var selected := []
var active_id := -1

func build(world,s):
	heads.clear()
	selected.clear()
	active_id = -1
	for id in world.parts:
		if not s.attached(id):
			continue
		var face = normal(id%12)
		var points = mounts(id%12)
		heads[id] = {}
		for i in points.size():
			var amount = s.turn(id,i)
			if amount>=1:
				continue
			var base = world.at(world.parts[id],Node3D.new(),points[i])
			base.quaternion = Quaternion(Vector3.UP,face)
			world.cylinder(base,0,.005,0,.05,.012,"2d2924")
			var head = world.at(base,Node3D.new(),Vector3.ZERO)
			world.cylinder(head,0,-.036,0,.017,.07,"8f7651")
			var cap = world.cylinder(head,0,0,0,.039,.036,"dcc391")
			cap.mesh.radial_segments = 6
			world.box(head,0,.019,0,.044,.002,.008,"4b3f31")
			heads[id][i] = head
			pose(head,amount)

func pose(head,t):
	head.position.y = .024+.056*t
	head.rotation.y = -TAU*2.5*t

func select_bolts(world,id,point,paired,blocked):
	if active_id in heads:
		for index in selected:
			if index in heads[active_id]:
				heads[active_id][index].get_child(1).material_override = world.material("dcc391")
	selected.clear()
	active_id = id
	if id<0 or not heads.has(id):
		return
	var remaining = heads[id].keys()
	remaining.sort_custom(func(a,b):
		return heads[id][a].get_parent().global_position.distance_squared_to(point) < heads[id][b].get_parent().global_position.distance_squared_to(point))
	selected = remaining.slice(0,2 if paired else 1)
	for i in selected:
		heads[id][i].get_child(1).material_override = world.material("ee5033" if blocked else "ffbf24")

func pop(world,sound,id,index):
	var head = heads[id][index]
	heads[id].erase(index)
	var body = world.at(world,RigidBody3D.new(),head.global_position)
	body.collision_layer = 0
	body.collision_mask = 1
	body.mass = .08
	body.continuous_cd = true
	body.physics_material_override = PhysicsMaterial.new()
	body.physics_material_override.bounce = .34
	world.shape(body,Vector3(.07,.07,.07))
	head.reparent(body)
	head.get_child(1).material_override = world.material("dcc391")
	body.linear_velocity = normal(id%12)*1.6 + Vector3(randf_range(-.45,.45),1.35,randf_range(-.45,.45))
	body.angular_velocity = Vector3(13,-9,16)
	body.contact_monitor = true
	body.max_contacts_reported = 2
	body.body_entered.connect(func(_hit): sound.spatial("ping",body.position,-17),CONNECT_ONE_SHOT)
	sound.spatial("pop",body.position,-7)
	body.create_tween().tween_interval(3).finished.connect(body.queue_free)
