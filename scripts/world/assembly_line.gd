class_name AssemblyLine
extends Node3D
## The Assembly's production line: a belt running out of the fog, through four stations,
## into the crusher. Cars arrive endlessly. When a car leaves the line (stripped and crushed
## at its station, or sent on as it is with the SEND lever), everything behind it moves up a
## station and a new car comes out of the fog at the back.
##
## Line space: the belt runs along +X. Station 0 is the back (nearest the fog entry), station
## STATIONS.size() - 1 is the head, next to the SEND lever and the crusher.
##
## Automation: each level of "line_arm" puts a wrecker arm on a station (head first). An arm
## unbolts whatever it can reach on its station's car, then sends the stripped shell on.

signal car_shipped(car: Car)
signal car_arrived(car: Car, station: int)
signal special_stripped(kind: StringName)

const STATIONS := [Vector3(-15, 0, 0), Vector3(-5, 0, 0), Vector3(5, 0, 0), Vector3(15, 0, 0)]
const ENTRY_X := -34.0
const CRUSHER_X := 26.0
const BELT_HALF_W := 1.35
const MOVE_TIME := 2.6
const ARRIVE_TIME := 4.0
const LINE_CARS := [&"line_saloon", &"line_ute"]
const CAR_COLORS := [Color(0.5, 0.5, 0.48), Color(0.3, 0.32, 0.35), Color(0.45, 0.2, 0.17), Color(0.62, 0.6, 0.55),
	Color(0.24, 0.3, 0.26), Color(0.4, 0.36, 0.3)]
## First names for the tags on the steering wheels. Prop says not to read them.
const NAMES := ["DAVE", "MARIA", "T. NGUYEN", "SHAZ", "BRIAN", "KEV", "ANA", "R.", "PRIYA", "COL", "JO", "MICK",
	"LEANNE", "SAM", "WAYNE", "DEB", "TOMAS", "BEV", "NEW STARTER"]

## The area that owns the line: provides car_def(id) -> CarDef (optional; falls back to loading
## res://data/cars/<id>.tres).
var area: Node3D
var cars: Array = []
## Cars still to come out of the fog: kinds of special car first ("speaker_box").
var specials: Array[StringName] = []
var rush := false
var arms: Array[LineArm] = []
var _moving := 0
var _rng := RandomNumberGenerator.new()
var _belt_mat: ShaderMaterial
var _belt_scroll := 0.0
var _gauge_fill: MeshInstance3D
var _gauge_mat: StandardMaterial3D
var _rush_lamps: Array[OmniLight3D] = []
var _lamp_mats: Array[StandardMaterial3D] = []
var _hum: AudioStreamPlayer3D


func _ready() -> void:
	_rng.randomize()
	cars.resize(STATIONS.size())
	_build_belt()
	_build_crusher()
	_build_entry()
	_build_lever()
	_build_gauge()
	GameState.item_bought.connect(func(id): if id == &"line_arm": sync_arms())


func _process(delta: float) -> void:
	_belt_scroll += delta * (0.6 if _moving > 0 else 0.05)
	if _belt_mat:
		_belt_mat.set_shader_parameter("uv_offset", Vector2(-_belt_scroll, 0))


# --- Cars --------------------------------------------------------------------------------

func car_def(id: StringName) -> CarDef:
	if id == &"speaker_box":
		return Finale.speaker_box_def()
	if area and area.has_method(&"car_def"):
		var d: CarDef = area.car_def(id)
		if d and d.id == id:
			return d
	return load("res://data/cars/%s.tres" % id)


func station_pos(i: int) -> Vector3:
	return STATIONS[i]


func station_of(car: Car) -> int:
	return cars.find(car)


func head_car() -> Car:
	for i in range(cars.size() - 1, -1, -1):
		if _valid(cars[i]):
			return cars[i]
	return null


func is_full() -> bool:
	for c in cars:
		if not _valid(c):
			return false
	return true


func _valid(c) -> bool:
	return c != null and is_instance_valid(c) and not c.is_crushed


## Fills every empty station, at once (no animation) or rolling in from the fog.
func fill(animate := true) -> void:
	for i in cars.size():
		if not _valid(cars[i]):
			spawn_car(i, &"", [], null, animate)


func spawn_car(station: int, kind: StringName = &"", removed: Array = [], color: Variant = null, animate := true) -> Car:
	if kind == &"":
		kind = specials.pop_front() if not specials.is_empty() else LINE_CARS[_rng.randi() % LINE_CARS.size()]
	var car := Car.new()
	car.name = "LineCar%d_%d" % [station, _rng.randi() % 100000]
	add_child(car)
	car.build(car_def(kind), removed, color if color is Color else CAR_COLORS[_rng.randi() % CAR_COLORS.size()])
	car.rotation.y = 0.0  # nose towards the crusher
	car.crushed.connect(_on_car_crushed)
	car.stripped.connect(_on_car_stripped)
	if kind != &"speaker_box":
		_dress_personal(car)
	cars[station] = car
	if animate:
		car.position = Vector3(ENTRY_X, 0, 0)
		_slide(car, STATIONS[station], ARRIVE_TIME)
		Sfx.play_3d(&"car_rise", to_global(STATIONS[0]), -8.0, 0.7, 0.05)
	else:
		car.position = STATIONS[station]
	car_arrived.emit(car, station)
	return car


## Queues a special car (e.g. Prop's speaker box) to be the next one off the fog.
func queue_special(kind: StringName) -> void:
	if not kind in specials:
		specials.append(kind)


func _slide(car: Car, to: Vector3, time: float) -> void:
	_moving += 1
	var tw := car.create_tween()
	tw.tween_property(car, "position", to, time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func(): _moving -= 1)
	if is_inside_tree():
		get_tree().create_timer(time + 0.2).timeout.connect(func(): _moving = maxi(_moving, 0))


## A car left the line at its station: close the gap behind it and call up a new one.
func _ship(car: Car) -> void:
	var i := cars.find(car)
	if i < 0:
		return
	cars[i] = null
	GameState.bump_stat(&"line_shipped")
	car_shipped.emit(car)
	if car.def.id == &"speaker_box":
		return
	_close_gap()


func _close_gap() -> void:
	# Everything behind an empty station moves up one, head first.
	for i in range(cars.size() - 1, 0, -1):
		if not _valid(cars[i]):
			for j in range(i - 1, -1, -1):
				if _valid(cars[j]):
					cars[i] = cars[j]
					cars[j] = null
					_slide(cars[i], STATIONS[i], MOVE_TIME)
					break
	if is_inside_tree():
		get_tree().create_timer(0.6).timeout.connect(func():
			for i in cars.size():
				if not _valid(cars[i]):
					spawn_car(i))
	Sfx.play_3d(&"clunk", to_global(Vector3(0, 0.5, 0)), -6.0, 0.6, 0.05)


func _on_car_crushed(car: Car) -> void:
	GameState.bump_stat(&"line_crushed")
	GameState.bump_stat(&"line_earned", car.def.shell_value)
	_ship(car)


func _on_car_stripped(car: Car) -> void:
	if car.def.id == &"speaker_box":
		special_stripped.emit(&"speaker_box")
		# The empty cabinet rides off into the crusher on its own.
		send(car, false)


## Sends a car down the belt into the crusher as it is. Parts still on it are lost; the
## shell still pays. This is what the SEND lever does to the head car.
func send(car: Car = null, count_as_send := true) -> bool:
	if car == null:
		car = head_car()
	if not _valid(car):
		return false
	var i := cars.find(car)
	car.is_crushed = true  # no more interaction; it's going
	if count_as_send:
		GameState.bump_stat(&"line_sent")
		Prop.event("first_send")
	var dist := CRUSHER_X - car.position.x
	var tw := car.create_tween()
	tw.tween_property(car, "position:x", CRUSHER_X, maxf(dist / 6.0, 0.6)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		Sfx.play_3d(&"crush", to_global(Vector3(CRUSHER_X, 1, 0)), 2.0, 0.8, 0.05)
		GameState.add_cash(car.def.shell_value)
		GameState.bump_stat(&"line_earned", car.def.shell_value)
		GameState.bump_stat(&"crushed"))
	tw.tween_property(car, "scale", Vector3(1.0, 0.2, 1.0), 0.35)
	tw.tween_property(car, "position:y", -2.0, 0.5)
	tw.tween_callback(car.queue_free)
	if i >= 0:
		cars[i] = null
		GameState.bump_stat(&"line_shipped")
		car_shipped.emit(car)
		_close_gap()
	return true


## Where a player the line takes ends up (LineRule's failure).
func crusher_point() -> Vector3:
	return to_global(Vector3(CRUSHER_X - 1.0, 0.4, 0))


# --- Human details -------------------------------------------------------------------------
# Every line car was somebody's: a name tag on the wheel, a lanyard on the mirror, a mug in
# the door pocket. Decoration only; none of it comes off.

func _dress_personal(car: Car) -> void:
	var b: Dictionary = car.def.body
	if b.is_empty():
		return
	var cf: float = b.cabin_front
	var by: float = b.belt_y
	var ry: float = b.roof_y
	var name_text: String = NAMES[_rng.randi() % NAMES.size()]
	if GameState.flags.get("assembly.revealed", false) and _rng.randf() < 0.15:
		name_text = "YOU"
	if has_meta(&"next_name"):
		name_text = String(get_meta(&"next_name"))
		remove_meta(&"next_name")
	var deco := Node3D.new()
	deco.name = "Personal"
	car.add_child(deco)
	# Steering wheel with a name tag clipped to it.
	Art.cylinder(deco, Vector3(cf - 0.32, by + 0.02, -0.38), 0.17, 0.03, Art.surface("plastic_dark"), 12, Vector3(0, 0, PI / 2 - 0.4))
	Art.box(deco, Vector3(cf - 0.34, by - 0.1, -0.38), Vector3(0.01, 0.06, 0.12), Greybox.mat(Color(0.9, 0.9, 0.86), 0.0, false))
	var tag := Greybox.label(deco, name_text, Vector3(cf - 0.348, by - 0.1, -0.38), 0.0022, Color(0.1, 0.1, 0.4), 32, 0.11)
	tag.rotation.y = -PI / 2
	# Lanyard hanging from the mirror: the same blue one the player's card hangs from.
	var blue := Greybox.mat(Color(0.12, 0.25, 0.6), 0.0, false)
	Art.box(deco, Vector3(cf - 0.3, ry - 0.2, 0.0), Vector3(0.01, 0.3, 0.02), blue)
	Art.box(deco, Vector3(cf - 0.3, ry - 0.38, 0.0), Vector3(0.01, 0.07, 0.05), Greybox.mat(Color(0.95, 0.95, 0.92), 0.0, false))
	# A mug on the dash, still warm-looking.
	Art.cylinder(deco, Vector3(cf - 0.2, by + 0.05, 0.4), 0.04, 0.09, Greybox.mat([Color(0.7, 0.2, 0.2), Color(0.9, 0.9, 0.85), Color(0.2, 0.4, 0.6)][_rng.randi() % 3]), 8)
	car.set_meta(&"name_tag", name_text)


# --- Wrecker arms ----------------------------------------------------------------------------

## One arm per level of "line_arm", head station first.
func sync_arms() -> void:
	var want := mini(GameState.level(&"line_arm"), STATIONS.size())
	while arms.size() < want:
		var station := STATIONS.size() - 1 - arms.size()
		var arm := LineArm.new()
		arm.name = "LineArm%d" % station
		arm.line = self
		arm.station = station
		add_child(arm)
		arm.position = STATIONS[station] + Vector3(0, 0, -2.6)
		arms.append(arm)


# --- Rush --------------------------------------------------------------------------------

func set_rush(on: bool) -> void:
	rush = on
	for l in _rush_lamps:
		l.light_color = Color(1.0, 0.35, 0.1) if on else Color(0.5, 0.9, 0.55)
		l.light_energy = 2.2 if on else 0.6
	for m in _lamp_mats:
		m.emission = Color(1.0, 0.35, 0.1) if on else Color(0.4, 0.9, 0.5)
	if _hum:
		_hum.pitch_scale = 1.25 if on else 0.8


## LineRule drives the gauge over the line.
func set_backlog(v: float) -> void:
	if _gauge_fill:
		_gauge_fill.scale.x = maxf(v, 0.001)
		_gauge_fill.position.x = -1.5 + 1.5 * v
		_gauge_mat.albedo_color = Color(0.9, 0.15, 0.08) if v >= LineRule.RED_MARK else Color(0.95, 0.65, 0.15)
		_gauge_mat.emission = _gauge_mat.albedo_color


# --- Save --------------------------------------------------------------------------------

func get_save_state() -> Dictionary:
	var out := []
	for c in cars:
		if _valid(c) and c.def.id != &"speaker_box":
			out.append(c.save_state())
		else:
			out.append(null)
	return {"cars": out}


func restore(d: Dictionary) -> void:
	var saved: Array = d.get("cars", [])
	for i in cars.size():
		var s = saved[i] if i < saved.size() else null
		if s == null:
			spawn_car(i, &"", [], null, false)
		else:
			spawn_car(i, StringName(s.get("car", "line_saloon")), s.get("removed", []), Color.html(s.get("color", "777777")), false)
	sync_arms()


# --- Building ----------------------------------------------------------------------------

func _build_belt() -> void:
	var length := CRUSHER_X - ENTRY_X + 6.0
	var mid := (CRUSHER_X + ENTRY_X) / 2.0
	_belt_mat = Art.surface("rubber").duplicate()
	Art.box(self, Vector3(mid, 0.005, 0), Vector3(length, 0.01, BELT_HALF_W * 2.0), _belt_mat)
	# Steel side rails with rollers, flush with the floor so parts can tumble off.
	var rail := Art.paint(Color(0.3, 0.31, 0.3), "painted_metal", 3.0)
	var hazard := Art.surface("hazard")
	for side in [-1.0, 1.0]:
		Art.box(self, Vector3(mid, 0.03, side * (BELT_HALF_W + 0.08)), Vector3(length, 0.06, 0.16), rail)
		Art.box(self, Vector3(mid, 0.004, side * (BELT_HALF_W + 0.45)), Vector3(length, 0.008, 0.25), hazard)
	for i in int(length / 1.5):
		var x := ENTRY_X - 3.0 + i * 1.5
		Art.box(self, Vector3(x, 0.012, 0), Vector3(0.05, 0.006, BELT_HALF_W * 2.0), Art.surface("steel_dark"))
	# Station plates and numbers painted on the floor.
	for i in STATIONS.size():
		var s: Vector3 = STATIONS[i]
		Greybox.label(self, "STATION %d" % (i + 1), s + Vector3(0, 0.02, BELT_HALF_W + 1.0), 0.02, Color(0.85, 0.8, 0.55), 48).rotation.x = -PI / 2
		for side in [-1.0, 1.0]:
			Art.box(self, s + Vector3(side * 2.8, 0.006, 0), Vector3(0.1, 0.012, BELT_HALF_W * 2.0 + 1.2), Art.surface("yellow_line"))
	_hum = AudioStreamPlayer3D.new()
	_hum.name = "BeltHum"
	_hum.stream = Sfx.loop_stream(&"amb_fluoro") if Sfx.has_sound(&"amb_fluoro") else null
	_hum.unit_size = 10.0
	_hum.max_distance = 60.0
	_hum.pitch_scale = 0.8
	_hum.volume_db = -10.0
	_hum.bus = &"Ambience"
	add_child(_hum)
	_hum.position = Vector3(0, 0.5, 0)
	if _hum.stream and DisplayServer.get_name() != "headless":
		_hum.play()


func _build_crusher() -> void:
	# A press over the end of the belt: two pillars, a heavy head, a black mouth.
	var steel := Art.paint(Color(0.25, 0.25, 0.24), "painted_metal", 3.0)
	var x := CRUSHER_X + 2.0
	for side in [-1.0, 1.0]:
		Art.solid(self, Vector3(x, 3.0, side * 2.4), Vector3(1.2, 6.0, 0.8), steel)
	Art.solid(self, Vector3(x, 6.4, 0), Vector3(1.8, 1.0, 5.6), steel)
	Art.box(self, Vector3(x, 4.2, 0), Vector3(1.6, 1.6, 4.0), Art.surface("steel_dark"))
	Art.box(self, Vector3(x + 0.5, 1.8, 0), Vector3(0.2, 3.6, 4.0), Greybox.mat(Color(0.01, 0.01, 0.01), 0.0, false))
	Art.box(self, Vector3(x - 0.6, 3.3, 0), Vector3(0.02, 0.2, 4.0), Art.surface("hazard"))
	Art.sign_text(self, "PROCESSING", Vector3(x - 0.62, 5.4, 0), 0.012, Color(0.85, 0.82, 0.6)).rotation.y = -PI / 2
	var red := OmniLight3D.new()
	red.light_color = Color(1.0, 0.25, 0.12)
	red.light_energy = 1.2
	red.omni_range = 6.0
	red.position = Vector3(x - 1.5, 3.0, 0)
	add_child(red)


func _build_entry() -> void:
	# A strip curtain hanging in the fog where the cars come in.
	var frame := Art.paint(Color(0.28, 0.28, 0.27), "painted_metal", 3.0)
	var x := ENTRY_X + 6.0
	for side in [-1.0, 1.0]:
		Art.box(self, Vector3(x, 2.0, side * 2.0), Vector3(0.2, 4.0, 0.2), frame)
	Art.box(self, Vector3(x, 4.0, 0), Vector3(0.3, 0.2, 4.2), frame)
	var strip := Greybox.mat(Color(0.45, 0.5, 0.48), 0.0, false)
	for i in 10:
		var m := Art.box(self, Vector3(x, 2.0, -1.8 + i * 0.4), Vector3(0.02, 3.9, 0.3), strip)
		m.transparency = 0.5


func _build_lever() -> void:
	var lever := SendLever.new()
	lever.name = "SendLever"
	lever.line = self
	add_child(lever)
	var head: Vector3 = STATIONS[STATIONS.size() - 1]
	lever.position = head + Vector3(3.6, 0, -BELT_HALF_W - 1.1)


func _build_gauge() -> void:
	# The backlog gauge on a gantry over the middle of the line, with rush lamps.
	var steel := Art.paint(Color(0.3, 0.3, 0.29), "painted_metal", 3.0)
	for side in [-1.0, 1.0]:
		Art.solid(self, Vector3(0, 2.6, side * 3.2), Vector3(0.3, 5.2, 0.3), steel)
	Art.box(self, Vector3(0, 5.3, 0), Vector3(0.4, 0.4, 6.8), steel)
	var panel := Node3D.new()
	panel.name = "BacklogGauge"
	add_child(panel)
	panel.position = Vector3(-0.25, 4.5, 0)
	panel.rotation.y = -PI / 2
	Art.box(panel, Vector3(0, 0, 0), Vector3(3.4, 0.9, 0.1), Art.paint(Color(0.15, 0.15, 0.14), "painted_metal", 3.0))
	Art.sign_text(panel, "BACKLOG", Vector3(0, 0.28, 0.06), 0.008, Color(0.9, 0.85, 0.6))
	_gauge_mat = StandardMaterial3D.new()
	_gauge_mat.albedo_color = Color(0.95, 0.65, 0.15)
	_gauge_mat.emission_enabled = true
	_gauge_mat.emission = _gauge_mat.albedo_color
	_gauge_mat.emission_energy_multiplier = 1.5
	_gauge_fill = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(3.0, 0.3, 0.04)
	_gauge_fill.mesh = bm
	_gauge_fill.material_override = _gauge_mat
	panel.add_child(_gauge_fill)
	_gauge_fill.position = Vector3(-1.5, -0.1, 0.07)
	_gauge_fill.scale.x = 0.001
	Art.box(panel, Vector3(-1.5 + 3.0 * LineRule.RED_MARK, -0.1, 0.1), Vector3(0.04, 0.5, 0.02), Greybox.mat(Color(0.9, 0.1, 0.05), 1.5, false))
	for z in [-2.6, 2.6]:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.2, 0.2, 0.2)
		m.emission_enabled = true
		m.emission = Color(0.4, 0.9, 0.5)
		m.emission_energy_multiplier = 2.0
		var bulb := Art.cylinder(self, Vector3(0, 5.65, z), 0.15, 0.3, m, 8)
		bulb.name = "RushLamp"
		_lamp_mats.append(m)
		var l := OmniLight3D.new()
		l.light_color = Color(0.5, 0.9, 0.55)
		l.light_energy = 0.6
		l.omni_range = 8.0
		l.position = Vector3(0, 5.3, z)
		add_child(l)
		_rush_lamps.append(l)


## The SEND lever at the head of the line: sends the head car into the crusher as it is.
class SendLever extends Node3D:
	var line: AssemblyLine
	var _handle: Node3D

	func _ready() -> void:
		var post := Art.solid(self, Vector3(0, 0.55, 0), Vector3(0.35, 1.1, 0.35), Art.paint(Color(0.62, 0.12, 0.08), "painted_metal", 4.0))
		post.set_meta(&"interact_target", self)
		_handle = Node3D.new()
		_handle.position = Vector3(0, 1.1, 0)
		add_child(_handle)
		Art.box(_handle, Vector3(0, 0.3, 0), Vector3(0.05, 0.6, 0.05), Art.surface("steel"))
		Art.box(_handle, Vector3(0, 0.62, 0), Vector3(0.12, 0.1, 0.12), Greybox.mat(Color(0.1, 0.1, 0.1)))
		var hit := StaticBody3D.new()
		hit.collision_layer = Greybox.LAYER_WORLD
		hit.collision_mask = 0
		hit.set_meta(&"interact_target", self)
		_handle.add_child(hit)
		Greybox.box_shape(hit, Vector3(0, 0.35, 0), Vector3(0.25, 0.75, 0.25))
		_handle.rotation.x = -0.5
		Art.sign_text(self, "SEND", Vector3(0, 0.8, 0.18), 0.006, Color(0.95, 0.9, 0.8))

	func get_prompt(_player) -> String:
		var c := line.head_car()
		if c == null:
			return ""
		var left := c.parts.size()
		if left == 0:
			return "[Hold E] SEND the head car on"
		return "[Hold E] SEND the head car on  (%d parts still in it are lost)" % left

	func get_hold_time() -> float:
		return 0.8

	func interact(_player) -> void:
		if line.send():
			Sfx.play_3d(&"clunk", global_position + Vector3.UP, 0.0, 0.8, 0.05)
			var tw := create_tween()
			tw.tween_property(_handle, "rotation:x", 0.5, 0.15)
			tw.tween_interval(0.6)
			tw.tween_property(_handle, "rotation:x", -0.5, 0.5)
