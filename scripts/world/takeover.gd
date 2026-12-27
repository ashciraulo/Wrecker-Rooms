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
var entering := false
var approached := false
var contraction: Tween
var finale := EndingScreen.new()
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
	add_child(finale)
	GameState.quota_set_completed.connect(_advance)
	GameState.quota_set_completed.connect(_check_gate)
	reached = 0
	_set_style(0.)
	_advance(-1)
	_check_gate(-1)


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
	var env: Environment = get_parent().base_environment()
	if env:
		env.ambient_light_color = _ramp(AMBIENT, value)
		env.fog_light_color = _ramp(FOG, value)
		env.fog_density = _ramp(FOG_DENSITY, value)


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
					# Keep the bench radio and its switch exposed.
					continue
				_backing(Vector3(10*side,1.8,z), Vector3(2.3,3.6,3.9), Vector3.RIGHT*side*1.2, completed)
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
	var light := OmniLight3D.new()
	light.position = Vector3(0,1.4,-6.1)
	light.light_color = Color("ff5e20")
	light.omni_range = 5.
	add_child(light)
	var beacon := light.create_tween().set_loops()
	beacon.tween_property(light,"light_energy",3.1,1.1)
	beacon.tween_property(light,"light_energy",.45,1.45)


func _physics_process(_delta: float) -> void:
	if not passage_open or entering:
		return
	var ws := get_parent() as Workshop
	var p := ws.player.global_position
	if p.z > -6.12:
		approached = true
	if approached and p.z < -6.58 and absf(p.x) < 1.23 and ws.player.input_enabled:
		entering = true
		_enter.call_deferred()


func _enter() -> void:
	var ws := get_parent() as Workshop
	GameState.flags["entered"] = true
	if ws.use_save and GameState.autosave_enabled:
		GameState.save_game(ws.save_path)
	finale.to_title = true
	finale.stage(ws, self, ws.player.camera.global_position, Vector3(0,1.68,-8.2),
		["There you are."], ["INSIDE", [
		"Behind the shutter is another workshop.",
		"The radio is still playing.",
		"On the other side of the wall, you hear yourself clock in."
		], Color("100409"), Color("f6dbb9")])
	finale.start_descent()
