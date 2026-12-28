extends Node3D
## The growths, and the change of style that comes with them. art_src/growth.py writes one fused
## skin per stage, cut into blocks: grow_<stage>_<block> and creep_<stage>_<face> replace the
## block's older mesh, add_<stage>_<material> stays for good. Everything shares the room origin.
const PARTS := ["enamel", "eye", "spawn", "slime", "void"]
const STAGES := 8
## The room's light at the start, at a third of the way (the everyday look) and at the end.
const LAMP := [Color(1, .95, .86), Color(1, .88, .62), Color(1.22, 1., .9)]
const AMBIENT := [Color(.68, .68, .66), Color(.6, .52, .36), Color(1.2, 1., .98)]
const FOG := [Color(.34, .35, .36), Color(.3, .26, .17), Color(.2, .07, .065)]
const FOG_DENSITY := [.008, .03, .03]
## How far the room has gone. Things built outside the room, like the Gullet, read it here.
static var reached := 0
var stage := 0
var gate: AnimatableBody3D
var passage_open := false
## The tunnel, once the middle mouth is open. In a new loop it is also how the player arrives.
var throat: Throat
var score: TunnelScore
var heard := false
var contraction: Tween
## 0 to 1. Drives every surface shader through the global `takeover` uniform.
var style := 0.
var lamps: Array[OmniLight3D] = []


func _ready() -> void:
	var body := preload("res://assets/takeover/anatomy.glb").instantiate()
	add_child(body)
	for mesh: MeshInstance3D in body.get_children():
		var fields := String(mesh.name).split("_")
		mesh.material_override = flesh_material(fields[2] if fields[2] in PARTS else "flesh")
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.set_meta("wave", int(fields[1]))
		# Meshes with the same slot are one place at different ages. Only the newest shows.
		mesh.set_meta("slot", "" if fields[0] == "add" else fields[0] + fields[2])
		mesh.hide()
	for light in get_parent().get_children():
		if light is OmniLight3D and light.position.y > 4:
			lamps.append(light)
	get_parent().chute.part_consumed.connect(_feed)
	GameState.quota_set_completed.connect(_advance)
	GameState.quota_set_completed.connect(_check_gate)
	reached = 0
	_set_style(0.)
	_advance(-1)
	_check_gate(-1)
	if not Throat.carried.is_empty():
		_arrive(Throat.carried)
		Throat.carried = {}


## The shared skin, or one of the hard details set into it. Cars use it too.
static func flesh_material(kind: String) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	if kind in PARTS:
		mat.shader = preload("res://scripts/visual/flesh_part.gdshader")
		mat.set_shader_parameter("kind", PARTS.find(kind))
	else:
		mat.shader = preload("res://scripts/visual/workshop_flesh.gdshader")
	mat.set_shader_parameter("tissue", preload("res://assets/textures/flesh.png"))
	return mat


static func _ramp(steps: Array, t: float) -> Variant:
	return lerp(steps[0], steps[1], t / .35) if t < .35 else lerp(steps[1], steps[2], (t - .35) / .65)


## Cleaner and simpler than the everyday look at 0, dirtier and bloodier towards 1.
func _set_style(value: float) -> void:
	style = value
	RenderingServer.global_shader_parameter_set(&"takeover", value)
	for lamp in lamps:
		lamp.light_color = _ramp(LAMP, value)
	_set_air(0.)


## The room's air, giving way to the tunnel's as the player goes deeper.
func _set_air(deep: float) -> void:
	var env: Environment = get_parent().base_environment()
	if env:
		env.ambient_light_color = _ramp(AMBIENT, style).lerp(Throat.AMBIENT, deep)
		env.fog_light_color = _ramp(FOG, style).lerp(Throat.FOG, deep)
		env.fog_density = lerpf(_ramp(FOG_DENSITY, style), .06, deep)
	var post: ShaderMaterial = get_parent().post_material()
	if post:
		post.set_shader_parameter("depth", deep)


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set(&"takeover", .35)


func _advance(completed: int) -> void:
	var next := mini(8, (GameState.quota_index + 1) / 2)
	if next <= stage:
		return
	for wave in range(stage + 1, next + 1):
		# Solid backing prevents loose parts and the camera disappearing into the walls.
		if wave >= 4 and wave <= 7:
			var z := -6.0 + (wave-4)*4.0
			for side in [-1,1]:
				if wave == 6 and side == 1:
					# Only as high as the bench, so the radio and its switch stay in reach.
					_backing(Vector3(10,.45,z), Vector3(2.3,.9,3.9), Vector3.RIGHT*1.2, completed)
					continue
				_backing(Vector3(10*side,1.8,z), Vector3(2.3,3.6,3.9), Vector3.RIGHT*side*1.2, completed)
		if wave == 8:
			# The front wall, between the things the player still uses.
			for span in [[-5.3,-2.95],[.0,1.35],[2.75,5.1],[7.95,9.9]]:
				_backing(Vector3((span[0]+span[1])*.5,2.,8), Vector3(span[1]-span[0],4.,.7), Vector3.BACK*.4, completed)
		if wave == 7 or wave == 8:
			for x in ([-6,6] if wave == 7 else [0]):
				_backing(Vector3(x,2.5,-8), Vector3(5.85,5,3.0), Vector3.FORWARD*1.55, completed)
	if stage < 7 and next >= 7:
		# Cover the steel with tissue before removing it during the six-second reveal.
		var chute: Chute = get_parent().chute
		if completed < 0:
			chute.transform_intake()
		else:
			var cover := create_tween()
			cover.tween_interval(4.2)
			cover.tween_callback(chute.transform_intake)
	stage = next
	reached = next
	_show_stage(completed >= 0)
	if completed >= 0:
		create_tween().tween_method(_set_style, style, stage / float(STAGES), 6.)
	else:
		_set_style(stage / float(STAGES))
	for car in get_parent().cars:
		if is_instance_valid(car):
			car.infest(stage, completed >= 0)
	for part in get_tree().get_nodes_in_group(&"loose_parts"):
		part.infest(stage, completed >= 0)
	if completed >= 0:
		Sfx.play_3d(&"chute_swallow", get_parent().chute.global_position, -3., .48)


## Shows each place at its newest age. New tissue swells out of what was already there, so a
## replaced mesh can go at once: its successor starts from the same surface.
func _show_stage(live: bool) -> void:
	var newest := {}
	for mesh in get_child(0).get_children():
		var slot: String = mesh.get_meta("slot")
		var wave: int = mesh.get_meta("wave")
		if slot != "" and wave <= stage:
			newest[slot] = maxi(newest.get(slot, 0), wave)
	for mesh in get_child(0).get_children():
		var slot: String = mesh.get_meta("slot")
		var wave: int = mesh.get_meta("wave")
		var show_it: bool = wave <= stage and (slot == "" or newest[slot] == wave)
		if show_it and not mesh.visible and live:
			mesh.material_override.set_shader_parameter("emergence", 0.)
			create_tween().tween_property(mesh.material_override, "shader_parameter/emergence", 1., 6.)
		mesh.visible = show_it


func _backing(at: Vector3, size: Vector3, offset: Vector3, completed: int) -> void:
	var body := AnimatableBody3D.new()
	if at.x == 0:
		gate = body
	body.collision_layer = Greybox.LAYER_WORLD
	body.collision_mask = 0
	body.position = at if completed < 0 else at + offset
	add_child(body)
	Greybox.box_shape(body,Vector3.ZERO,size)
	if completed >= 0:
		var movement := create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
		movement.tween_property(body,"position",at,5.).set_trans(Tween.TRANS_SINE)


func _animate(value: float, parameter: String) -> void:
	for mesh in get_child(0).get_children():
		if mesh.visible:
			mesh.material_override.set_shader_parameter(parameter,value)


func _feed(_part: Part, _value: int) -> void:
	if stage == 0 or (contraction and contraction.is_running()):
		return
	contraction = create_tween()
	contraction.tween_method(_animate.bind("swallow"),0.,1.,.16)
	contraction.tween_method(_animate.bind("swallow"),1.,0.,.64)


func _check_gate(completed: int) -> void:
	if GameState.all_quotas_done():
		_open_gate.call_deferred(completed >= 0)


func _open_gate(live: bool) -> void:
	if passage_open or not is_inside_tree():
		return
	var ws := get_parent() as Workshop
	passage_open = true
	gate.collision_layer = 0
	var middle: Car = ws.cars[1]
	ws.cars[1] = null
	if is_instance_valid(middle):
		middle.is_crushed = true
		var lower := middle.create_tween()
		lower.tween_property(middle,"position:y",-2.5,1.6 if live else .01)
		lower.tween_callback(middle.queue_free)
	if GameState.shift_active:
		GameState.clock_out()
	if live:
		Sfx.play_3d(&"door_rattle",Vector3(0,2,-7),0.,.53)
		create_tween().tween_method(_animate.bind("gape"),0.,1.,3.)
	else:
		_animate(1.,"gape")
	ws.open_middle_door(true)
	_add_throat(false)
	var light := OmniLight3D.new()
	light.position = Vector3(0,1.4,-6.1)
	light.light_color = Color("ff5e20")
	light.omni_range = 5.
	add_child(light)
	var beacon := light.create_tween().set_loops()
	beacon.tween_property(light,"light_energy",3.1,1.1)
	beacon.tween_property(light,"light_energy",.45,1.45)


func _add_throat(way_out: bool) -> void:
	throat = Throat.new(way_out)
	add_child(throat)
	throat.turned.connect(_turn)


func _physics_process(_delta: float) -> void:
	if throat == null:
		return
	var ws := get_parent() as Workshop
	var p := ws.player
	throat.follow(p)
	if throat == null or not is_inside_tree():
		return
	var deep := throat.depth()
	_set_air(deep)
	p.wading = smoothstep(.2, 2.5, throat.along)
	ws.hud.in_tunnel = throat.along > 1.
	var ambience: WorkshopAmbience = ws.get_node("Ambience")
	ambience.room_tone.volume_db = lerpf(-14., -50., deep)
	if throat.along > 1.:
		if score == null:
			_enter(ws)
		score.progress = throat.progress()
	elif score and (throat.along <= 0. or throat.way_out):
		score.leave()
		score = null
	if throat.way_out:
		if not heard and throat.along < 15. and throat.along > 0.:
			# From the far side of the wall you hear yourself clock in.
			heard = true
			Sfx.play_3d(&"clock_punch", ws.get_node("TimeClock").global_position, 4., .92)
		if p.global_position.z > -4.6:
			_seal(ws)


func _enter(ws: Workshop) -> void:
	score = TunnelScore.new()
	get_tree().root.add_child(score)
	while not ws.player.held.is_empty():
		ws.player.drop_one(false)
	if not throat.way_out:
		Prop.say("There you are.")
		Playtest.journal.event("enter_mouth")


## Halfway. The first time, the workshop behind the player is swapped for a new one.
func _turn() -> void:
	if throat.way_out:
		return
	var p: Player = get_parent().player
	Throat.carried = {"at": p.global_position, "yaw": p.rotation.y, "pitch": p.camera.rotation.x,
		"velocity": p.velocity, "bob": p._bob, "age": throat._age, "score": score,
		"loop": int(GameState.flags.get("loop", 0)) + 1}
	set_physics_process(false)
	_begin_again.call_deferred(get_parent())


## Everything goes back to the first day, in one frame and out of sight of the player.
static func _begin_again(old: Workshop) -> void:
	var tree := old.get_tree()
	var host := old.get_parent()
	var next: Workshop = load(old.scene_file_path).instantiate() if old.scene_file_path != "" else Workshop.new()
	next.use_save = old.use_save
	next.save_path = old.save_path
	var current := tree.current_scene == old
	Prop.clear()
	host.remove_child(old)
	if old.use_save:
		GameState.delete_save(old.save_path)
	GameState.reset()
	host.add_child(next)
	if current:
		tree.current_scene = next
	old.queue_free()


## A clean workshop, except for the mouth the player is about to walk out of.
func _arrive(from: Dictionary) -> void:
	var ws := get_parent() as Workshop
	GameState.flags["loop"] = from.loop
	ws.cars[1].queue_free()
	ws.cars[1] = null
	ws.open_middle_door(true)
	_add_throat(true)
	throat._age = from.age
	score = from.score if is_instance_valid(from.score) else null
	var p := ws.player
	p.global_position = from.at
	p.rotation.y = from.yaw
	p.camera.rotation.x = from.pitch
	p.velocity = from.velocity
	p._bob = from.bob
	p.wading = 1.
	throat.follow(p)
	_set_air(throat.depth())
	ws.hud.in_tunnel = true


## Out, and clear of the lips. The mouth shuts, the wall heals and work starts over.
func _seal(ws: Workshop) -> void:
	var gone := throat
	throat = null
	_set_air(0.)
	ws.player.wading = 0.
	ws.hud.in_tunnel = false
	gone.shut(ws)
	gone.closed.connect(func():
		if ws.cars[1] == null:
			ws.spawn_car(1))
	Prop.event("intro")
	Playtest.journal.event("loop", {"loop": GameState.flags.get("loop", 0)})
