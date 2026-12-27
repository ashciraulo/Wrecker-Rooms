extends Node3D
## Blender exports a separate mesh per material and wave. All waves share the room origin.
const SURFACES := {
	"sinew":["ac534c", .29, 1., .09], "bruise":["541d37", .32, 1., .04],
	"muscle":["812331", .29, 1., .08], "spawn":["e8ad81", .2, 1., .25],
	"vein":["481839", .25, 1., .04], "lining":["842e39", .38, 1., .05],
	"pupil":["0c0309", .22, 0., 0.], "amber":["ff812b", .18, 0., 1.2], "slime":["ffcf9a", .19, 0., .28],
	"bone":["c9a389", .43, 0., .07], "enamel":["f3d3a6", .23, 0., .12],
	"void":["100711", .61, 0., 0.]
}
var stage := 0
var gate: AnimatableBody3D
var passage_open := false
var entering := false
var approached := false
var contraction: Tween
var finale := EndingScreen.new()
var grain := NoiseTexture2D.new()
var lamps: Array[OmniLight3D] = []


func _ready() -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = .032
	noise.fractal_octaves = 5
	grain.noise = noise
	grain.seamless = true
	var body := preload("res://assets/takeover/anatomy.glb").instantiate()
	add_child(body)
	for mesh in body.get_children():
		var fields := String(mesh.name).split("_")
		var props: Array = SURFACES[fields[1]]
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://scripts/visual/workshop_flesh.gdshader")
		mat.set_shader_parameter("grain", grain)
		mat.set_shader_parameter("pigment", Color(props[0]))
		mat.set_shader_parameter("wet", props[1])
		mat.set_shader_parameter("pulse", props[2])
		mat.set_shader_parameter("glow", props[3])
		if fields[1] in ["amber","pupil"]:
			mat.set_shader_parameter("gaze",1. if fields[1]=="pupil" else .56)
		mat.set_shader_parameter("throat",fields[1]=="void")
		mesh.material_override = mat
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.set_meta("wave", int(fields[0].substr(1)))
		mesh.hide()
	for light in get_parent().get_children():
		if light is OmniLight3D and light.position.y > 4:
			lamps.append(light)
	get_parent().chute.part_consumed.connect(_feed)
	add_child(finale)
	GameState.quota_set_completed.connect(_advance)
	GameState.quota_set_completed.connect(_check_gate)
	_advance(-1)
	_check_gate(-1)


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
	for mesh in get_child(0).get_children():
		if mesh.visible or mesh.get_meta("wave") > stage:
			continue
		mesh.show()
		if completed >= 0:
			var mat: ShaderMaterial = mesh.material_override
			mat.set_shader_parameter("emergence", 0.)
			create_tween().tween_property(mat,"shader_parameter/emergence",1.,6.0)
	for lamp in lamps:
		lamp.light_color = Color(1,.88,.62).lerp(Color(1,.34,.28), pow(stage/8.,1.6))
	if completed >= 0:
		Sfx.play_3d(&"chute_swallow", get_parent().chute.global_position, -3., .48)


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
