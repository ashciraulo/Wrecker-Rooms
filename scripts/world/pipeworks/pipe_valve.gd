class_name PipeValve
extends Node3D
## A valve on a pipe in the Pipeworks: a red hand wheel, a pressure gauge and a warning lamp.
## PressureRule makes one knock (start_knocking); its gauge climbs to the red. Holding E on
## the wheel turns it and bleeds the pipe (bled is emitted).

signal bled(valve: PipeValve)

const HOLD := 1.2

var mats := {}
var knocking := false
var pressure := 0.0  # 0..1, the needle
var _wheel: Node3D
var _needle: Node3D
var _lamp: OmniLight3D
var _lamp_mesh: MeshInstance3D
var _lamp_on: Material
var _lamp_off: Material
var _t := 0.0


func _ready() -> void:
	var pipe: Material = mats.get("pipe", Art.surface("steel_dark"))
	var red: Material = mats.get("red", Art.paint(Color(0.55, 0.12, 0.08), "painted_metal", 3.0))
	# A stub of pipe out of the wall, the wheel on the end.
	Art.cylinder(self, Vector3(0, 0, 0.12), 0.07, 0.24, pipe, 8, Vector3(PI / 2, 0, 0))
	_wheel = Node3D.new()
	_wheel.position = Vector3(0, 0, 0.26)
	add_child(_wheel)
	Art.cylinder(_wheel, Vector3.ZERO, 0.22, 0.04, red, 12, Vector3(PI / 2, 0, 0))
	Art.cylinder(_wheel, Vector3(0, 0, 0.0), 0.15, 0.06, Art.surface("steel_dark"), 10, Vector3(PI / 2, 0, 0))
	for a in 4:
		var spoke := Art.box(_wheel, Vector3.ZERO, Vector3(0.42, 0.035, 0.035), red)
		spoke.rotation.z = a * PI / 4.0
	var hit := StaticBody3D.new()
	hit.collision_layer = Greybox.LAYER_WORLD
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.25
	sh.height = 0.12
	cs.shape = sh
	cs.rotation.x = PI / 2
	hit.add_child(cs)
	hit.position = Vector3(0, 0, 0.26)
	hit.set_meta(&"interact_target", self)
	add_child(hit)
	# The gauge, above the wheel.
	var face := Art.cylinder(self, Vector3(0, 0.45, 0.06), 0.11, 0.03, Greybox.mat(Color(0.92, 0.9, 0.84), 0.0, false), 12, Vector3(PI / 2, 0, 0))
	face.name = "Gauge"
	Art.box(self, Vector3(0.06, 0.5, 0.078), Vector3(0.05, 0.015, 0.002), Greybox.mat(Color(0.8, 0.1, 0.08), 0.0, false))
	_needle = Node3D.new()
	_needle.position = Vector3(0, 0.45, 0.08)
	add_child(_needle)
	Art.box(_needle, Vector3(0, 0.04, 0), Vector3(0.012, 0.08, 0.004), Greybox.mat(Color(0.05, 0.05, 0.05), 0.0, false))
	# The lamp.
	_lamp_off = Greybox.mat(Color(0.3, 0.08, 0.05), 0.0, false)
	_lamp_on = Greybox.mat(Color(1.0, 0.2, 0.1), 5.0, false)
	_lamp_mesh = Art.cylinder(self, Vector3(0.22, 0.45, 0.05), 0.04, 0.05, _lamp_off, 8, Vector3(PI / 2, 0, 0))
	_lamp = OmniLight3D.new()
	_lamp.position = Vector3(0.22, 0.45, 0.3)
	_lamp.light_color = Color(1.0, 0.25, 0.12)
	_lamp.light_energy = 0.0
	_lamp.omni_range = 4.0
	add_child(_lamp)
	_set_needle(0.0)


func start_knocking() -> void:
	knocking = true
	_t = 0.0


func stop() -> void:
	knocking = false
	_lamp.light_energy = 0.0
	_lamp_mesh.material_override = _lamp_off
	var tw := create_tween()
	tw.tween_method(_set_needle, pressure, 0.0, 1.5)


func set_pressure(p: float) -> void:
	_set_needle(clampf(p, 0.0, 1.0))


func _set_needle(p: float) -> void:
	pressure = p
	_needle.rotation.z = lerpf(2.2, -1.2, p)


func _process(delta: float) -> void:
	if not knocking:
		return
	_t += delta
	var on := fmod(_t, maxf(0.15, 0.6 - pressure * 0.45)) < 0.12
	_lamp.light_energy = 1.4 if on else 0.0
	_lamp_mesh.material_override = _lamp_on if on else _lamp_off
	_needle.rotation.z += sin(_t * 40.0) * 0.02 * pressure


func get_prompt(_p) -> String:
	return "[Hold E] Turn the valve" if knocking else "[Hold E] Turn the valve  (it's tight)"


func get_hold_time() -> float:
	return HOLD


func interact(_p) -> void:
	var tw := create_tween()
	tw.tween_property(_wheel, "rotation:z", _wheel.rotation.z - TAU * (1.5 if knocking else 0.1), 0.8)
	if knocking:
		HorrorSounds.play(&"dread_swell", global_position, -10.0, 3.0)
		stop()
		bled.emit(self)
	else:
		Sfx.play_3d(&"spanner_turn", global_position, -8.0, 0.6)
