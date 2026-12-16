class_name Assembly
extends WreckArea
## Area 5: the Assembly. A production line in a space with no walls or ceiling, conveyors
## running into fog in every direction. Cars come down the line endlessly; the player strips
## them at four stations and keeps the line moving. The reveal and the endings happen here.
##
## Area space: the line runs along +X through the middle (AssemblyLine draws the machine);
## the foreman's island (Chute, board, clock, catalogue) sits on the +Z side, facing it.
##
## The bays are the line's stations, head first: bay 0 is next to the crusher and the SEND
## lever. When a car leaves the line (crushed at its station, sent on with the lever, or
## sent on by a wrecker arm) every car behind it moves up a station, and new cars roll in
## out of the fog at the back. Every car that leaves counts as shipped (stat line_shipped),
## which is what the rule (LineRule) and the quotas care about.

## Emitted for every car that leaves the line, however it went.
signal car_shipped(car: Car)
## A special car (Prop's speaker box) has had its last part taken off.
signal special_stripped(kind: StringName)

const ORIGIN := Vector3(0, 0, 300)
const ISLAND_Z := 9.0
const FLOOR_HALF := 70.0
const MOVE_TIME := 2.6
const ARRIVE_TIME := 4.0
## The Auditor's old clock shows up out here, at the end of a dim walkway, once it's time.
const AUDITOR_CLOCK_SPOT := Vector3(-30, 0, 20)
const GLIMPSE_SPOTS := [Vector3(-30, 0, 22), Vector3(36, 0, -16), Vector3(-42, 0, -18), Vector3(8, 0, -36), Vector3(44, 0, 14)]
## Where the Overtime walks in from, out of the fog.
const OVERTIME_ENTRIES := [Vector3(-40, 0, 6), Vector3(40, 0, 6), Vector3(0, 0, -30), Vector3(0, 0, 34)]
## The door back to the rest of the works stands on its own at the end of the island.
const DOOR_POS := Vector3(-9.5, 0, ISLAND_Z)
const SKY := Color(0.05, 0.05, 0.055)

var line: AssemblyLine
var finale: Finale
var door: AreaDoor
## Kinds of special car to send down next, before any ordinary ones.
var specials: Array[StringName] = []
var _pending_spawn := false


func _init() -> void:
	area_id = &"assembly"
	display_name = "The Assembly"
	stat_prefix = "line"
	origin = ORIGIN
	extent = Vector2(FLOOR_HALF, FLOOR_HALF)
	key_id = &"assembly_key"
	car_mix = {&"line_saloon": 0.6, &"line_ute": 0.4}
	car_colors = AssemblyLine.CAR_COLORS
	auto_respawn = false
	gofer_upgrade = &"line_gofer"
	arm_upgrade = &"line_arm"
	arrive_pos = DOOR_POS + Vector3(1.3, 0.05, 0)
	arrive_yaw = -PI / 2
	grade = {"shadow_tone": Vector3(0.92, 0.95, 1.0), "highlight_tone": Vector3(1.0, 0.97, 0.92)}
	for s in AssemblyLine.STATIONS:
		bays.append({"pos": s, "yaw": 0.0})


# --- Building ----------------------------------------------------------------------------

## The Assembly's sky: near-black, with thick grey fog that hides where the floor ends.
func _make_environment() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = SKY
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.56, 0.6)
	e.ambient_light_energy = 0.45
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 1.1
	e.fog_enabled = true
	e.fog_light_color = Color(0.16, 0.16, 0.17)
	e.fog_density = 0.045
	e.glow_enabled = true
	e.glow_intensity = 0.6
	e.glow_bloom = 0.0
	e.glow_hdr_threshold = 1.1
	return e


func _build() -> void:
	line = AssemblyLine.new()
	line.name = "Line"
	line.area = self
	add_child(line)
	_build_floor()
	_build_island()
	_build_far_lines()
	_build_walkway()
	AuditorClue.place(self, "assembly", "They put my card back in the rack face down so I'd stop looking at it. Turn yours over. Punch it the other way. The clock remembers when you came in. R.",
		Vector3(AssemblyLine.CRUSHER_X + 2.61, 1.3, -2.4), PI / 2)
	finale = Finale.new(self)
	add_child(finale)


func _ready() -> void:
	super()
	_build_door()


## The door back out, and the way in: at the far end of the Undercroft's Deep (Workshop wall
## as a fallback if the Undercroft is missing).
func _build_door() -> void:
	door = AreaDoor.new()
	door.name = "DoorOut"
	door.workshop = workshop
	door.label_text = "UNDERCROFT"
	door.leaf_color = Color(0.4, 0.42, 0.4)
	add_child(door)
	door.position = DOOR_POS
	door.rotation.y = PI / 2
	var entrance := AreaDoor.new()
	entrance.name = "AssemblyDoor"
	entrance.workshop = workshop
	entrance.key_id = key_id
	entrance.label_text = "ASSEMBLY"
	entrance.locked_text = "ASSEMBLY. Locked. (Prop has the key.)"
	entrance.prompt_text = "[E] Go through to the Assembly"
	entrance.leaf_color = Color(0.25, 0.27, 0.3)
	entrance.target_pos = to_global(arrive_pos)
	entrance.target_yaw = arrive_yaw
	entrance.arrive_event = "enter_assembly"
	# The way in is at the far end of the Undercroft's Deep (south-east corner, east wall).
	var under := workshop.get_area(&"undercroft")
	if under:
		under.add_child(entrance)
		entrance.position = Undercroft.ASSEMBLY_DOOR
	else:
		workshop.add_child(entrance)
		entrance.position = Vector3(9.97, 0, -5.2)
	entrance.rotation.y = -PI / 2
	door.target_pos = entrance.to_global(Vector3(0, 0.05, 1.3))
	door.target_yaw = entrance.rotation.y


func _build_floor() -> void:
	# Dark floor to the edge of the fog. No walls. No ceiling.
	Art.solid(self, Vector3(0, -0.1, 0), Vector3(FLOOR_HALF * 2.0, 0.2, FLOOR_HALF * 2.0), Art.surface("concrete", Color(0.36, 0.36, 0.38)))
	var plate := Art.paint(Color(0.24, 0.24, 0.25), "diamond_plate", 0.5)
	for z in [-4.0, 4.0]:
		Art.box(self, Vector3(0, 0.003, z), Vector3(80.0, 0.006, 3.0), plate)
	var yellow := Art.surface("yellow_line")
	for x in [-2.0, 2.0]:
		Art.box(self, Vector3(x, 0.006, ISLAND_Z + 15.0), Vector3(0.12, 0.012, 24.0), yellow)


func _build_island() -> void:
	# A free-standing back panel with the board and the clock on it, the Chute in front.
	var panel := Art.paint(Color(0.35, 0.36, 0.34), "painted_metal", 2.0)
	var back_z := ISLAND_Z + 1.65
	Art.solid(self, Vector3(0, 2.0, back_z), Vector3(14.0, 4.0, 0.25), panel)
	Art.box(self, Vector3(0, 0.6, back_z - 0.14), Vector3(14.0, 1.2, 0.04), Art.surface("wall_lower"))
	Art.box(self, Vector3(0, 4.05, back_z), Vector3(14.4, 0.15, 0.4), Art.surface("steel_dark"))
	Art.sign_text(self, "ASSEMBLY", Vector3(4.6, 3.55, back_z - 0.14), 0.011, Color(0.88, 0.85, 0.7), 64).rotation.y = PI
	Art.solid(self, Vector3(0, 0.05, ISLAND_Z), Vector3(14.0, 0.1, 3.4), Art.surface("diamond_plate"))
	Art.box(self, Vector3(0, 0.11, ISLAND_Z - 1.72), Vector3(14.0, 0.02, 0.1), Art.surface("hazard"))
	add_hub(Vector3(0, 0.1, ISLAND_Z + 1.5), PI)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, 4.6, ISLAND_Z - 1.0)
	lamp.light_color = Color(1.0, 0.86, 0.62)
	lamp.light_energy = 1.4
	lamp.omni_range = 9.0
	lamp.add_to_group(&"area_lights")
	add_child(lamp)


## Other lines out in the fog, running for ever, with cars that never stop and figures
## standing at them who never move. Visual only; nothing out there can be reached.
func _build_far_lines() -> void:
	var belt := Art.surface("rubber")
	var rail := Art.surface("steel_dark")
	var body_mats := []
	for c in [Color(0.4, 0.4, 0.4), Color(0.3, 0.32, 0.35), Color(0.45, 0.2, 0.17), Color(0.6, 0.58, 0.52)]:
		body_mats.append(Art.paint(c))
	var black := Greybox.mat(Color(0.04, 0.04, 0.045), 0.0, false)
	for z in [-26.0, -48.0, 30.0, 52.0]:
		Art.box(self, Vector3(0, 0.25, z), Vector3(FLOOR_HALF * 2.0, 0.5, 2.8), belt)
		Art.box(self, Vector3(0, 0.52, z - 1.45), Vector3(FLOOR_HALF * 2.0, 0.08, 0.1), rail)
		Art.box(self, Vector3(0, 0.52, z + 1.45), Vector3(FLOOR_HALF * 2.0, 0.08, 0.1), rail)
		var flow := FarFlow.new()
		flow.name = "FarFlow"
		add_child(flow)
		flow.position = Vector3(0, 0.5, z)
		flow.speed = 1.2 + _rng.randf() * 0.8
		for i in 12:
			var car := Node3D.new()
			flow.add_child(car)
			car.position.x = -FLOOR_HALF + i * (FLOOR_HALF * 2.0 / 12.0)
			var m: Material = body_mats[_rng.randi() % body_mats.size()]
			Art.box(car, Vector3(0, 0.55, 0), Vector3(4.4, 0.7, 1.7), m)
			Art.box(car, Vector3(-0.2, 1.15, 0), Vector3(2.2, 0.55, 1.5), m)
			flow.cars.append(car)
		# Workers who stand at the far lines. They don't move. They're always facing you.
		for i in 3:
			var fig := Node3D.new()
			add_child(fig)
			fig.position = Vector3(_rng.randf_range(-40, 40), 0, z + (2.2 if z < 0 else -2.2))
			fig.add_to_group(&"assembly_watchers")
			Art.box(fig, Vector3(0, 0.9, 0), Vector3(0.45, 1.0, 0.25), black)
			Art.box(fig, Vector3(0, 1.62, 0), Vector3(0.24, 0.28, 0.22), black)
			for sx in [-0.12, 0.12]:
				Art.box(fig, Vector3(sx, 0.22, 0), Vector3(0.11, 0.44, 0.11), black)


## A dim walkway of floor lamps out to where the old clock appears.
func _build_walkway() -> void:
	var from := Vector3(-6, 0, ISLAND_Z + 2.5)
	var to := AUDITOR_CLOCK_SPOT
	var n := 6
	var glow := Greybox.mat(Color(0.7, 0.85, 1.0), 1.5, false)
	for i in n:
		var p := from.lerp(to, float(i + 1) / float(n + 1))
		Art.cylinder(self, p + Vector3(0, 0.5, 0), 0.04, 1.0, Art.surface("steel_dark"), 6)
		Art.cylinder(self, p + Vector3(0, 1.05, 0), 0.08, 0.1, glow, 6)
		var l := OmniLight3D.new()
		l.position = p + Vector3(0, 1.1, 0)
		l.light_color = Color(0.7, 0.85, 1.0)
		l.light_energy = 0.35
		l.omni_range = 3.0
		add_child(l)


func _process(_delta: float) -> void:
	# The far watchers always face the player.
	if player_inside and workshop.player:
		var pp := workshop.player.global_position
		for w in get_tree().get_nodes_in_group(&"assembly_watchers"):
			var t := Vector3(pp.x, w.global_position.y, pp.z)
			if t.distance_to(w.global_position) > 0.5:
				w.look_at(t, Vector3.UP)


func _on_player_inside(inside: bool) -> void:
	if inside:
		Prop.event("enter_assembly")


# --- Queries used by the rule, the horror and the endings ---------------------------------

func is_player_inside() -> bool:
	return workshop != null and workshop.player != null and workshop.player_area() == area_id


func auditor_clock_spot() -> Vector3:
	return AUDITOR_CLOCK_SPOT


func glimpse_spots() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for s in GLIMPSE_SPOTS:
		out.append(to_global(s))
	return out


## Where a player the line takes ends up (LineRule's failure).
func crusher_point() -> Vector3:
	return to_global(Vector3(AssemblyLine.CRUSHER_X - 1.0, 0.4, 0))


func set_rush(on: bool) -> void:
	line.set_rush(on)


func set_backlog(v: float) -> void:
	line.set_backlog(v)


# --- The line -----------------------------------------------------------------------------

func _valid(c) -> bool:
	return c != null and is_instance_valid(c) and not c.is_crushed


## A station is taken while its car exists, even if it's being crushed where it stands.
func _occupied(c) -> bool:
	return c != null and is_instance_valid(c)


## The car nearest the crusher.
func head_car() -> Car:
	for c in cars:
		if _valid(c):
			return c
	return null


## Queues a special car (Prop's speaker box) to be the next one out of the fog.
func queue_special(kind: StringName) -> void:
	if not kind in specials:
		specials.append(kind)


func pick_kind() -> StringName:
	if not specials.is_empty():
		return specials.pop_front()
	return super()


func spawn_car(bay: int, kind: StringName = &"", removed: Array = [], color: Variant = null, animate: bool = true) -> Car:
	if kind == &"":
		kind = pick_kind()
	if kind != &"speaker_box":
		return super(bay, kind, removed, color, animate)
	var car := Car.new()
	car.name = "SpeakerBox"
	add_child(car)
	car.position = bays[bay].pos
	car.build(Finale.speaker_box_def())
	car.crushed.connect(_on_car_crushed.bind(bay))
	cars[bay] = car
	_on_car_spawned(car, bay)
	if animate:
		_arrive(car, bay)
	return car


func _on_car_spawned(car: Car, _bay: int) -> void:
	car.stripped.connect(_on_car_stripped)
	if car.def.id != &"speaker_box":
		line.dress_personal(car)


## Cars roll in out of the fog at the entry and slide up to their station.
func _arrive(car: Car, bay: int) -> void:
	var to: Vector3 = bays[bay].pos
	car.position = Vector3(AssemblyLine.ENTRY_X, to.y, to.z)
	_slide(car, to, ARRIVE_TIME * clampf((to.x - AssemblyLine.ENTRY_X) / 40.0, 0.5, 1.2))
	Sfx.play_3d(&"car_rise", to_global(Vector3(AssemblyLine.ENTRY_X + 8.0, 0.5, 0)), -8.0, 0.7, 0.05)


func _slide(car: Car, to: Vector3, time: float) -> void:
	line.moving += 1
	var tw := car.create_tween()
	tw.tween_property(car, "position", to, time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func(): line.moving = maxi(line.moving - 1, 0))


func _on_car_crushed(car: Car, _bay: int) -> void:
	var i := cars.find(car)
	if i < 0:
		return
	super(car, i)
	_shipped(car)


## The speaker box's last part is off: that's the takeover. Ordinary stripped cars wait
## for the player (or an arm) to crush them.
func _on_car_stripped(car: Car) -> void:
	if car.def.id == &"speaker_box":
		special_stripped.emit(&"speaker_box")
		finale.takeover_ending()
		send(car, false)


## Sends a car down the belt into the crusher as it is. Parts still on it are lost; the
## shell still pays. This is what the SEND lever does to the head car.
func send(car: Car = null, count_as_send := true) -> bool:
	if car == null:
		car = head_car()
	if not _valid(car):
		return false
	var i := cars.find(car)
	car.is_crushed = true  # no more interaction: it's going
	if count_as_send:
		GameState.bump_stat(&"line_sent")
		Prop.event("first_send")
	var dist := AssemblyLine.CRUSHER_X - car.position.x
	var tw := car.create_tween()
	tw.tween_property(car, "position:x", AssemblyLine.CRUSHER_X, maxf(dist / 6.0, 0.6)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		Sfx.play_3d(&"crush", to_global(Vector3(AssemblyLine.CRUSHER_X, 1, 0)), 2.0, 0.8, 0.05))
	tw.tween_property(car, "scale", Vector3(1.0, 0.2, 1.0), 0.35)
	tw.tween_property(car, "position:y", -2.0, 0.5)
	tw.tween_callback(car.queue_free)
	GameState.add_cash(car.def.shell_value)
	GameState.bump_stat(&"crushed")
	GameState.bump_stat(&"line_earned", car.def.shell_value)
	GameState.bump_stat(&"line_crushed")
	if i >= 0:
		cars[i] = null
		car_cleared.emit(i)
	_shipped(car)
	return true


func _shipped(car: Car) -> void:
	GameState.bump_stat(&"line_shipped")
	car_shipped.emit(car)
	Prop.event("first_line_car")
	_close_gap()


## Everything behind an empty station moves up one, head first; then the back fills from
## the fog.
func _close_gap() -> void:
	for i in cars.size():
		if _occupied(cars[i]):
			continue
		var j := i + 1
		while j < cars.size() and not _occupied(cars[j]):
			j += 1
		if j >= cars.size() or cars[j].is_crushed:
			break  # nothing behind, or the next car is being crushed where it stands: wait for it
		cars[i] = cars[j]
		cars[j] = null
		_slide(cars[i], bays[i].pos, MOVE_TIME)
	Sfx.play_3d(&"clunk", to_global(Vector3(0, 0.5, 0)), -6.0, 0.6, 0.05)
	if not _pending_spawn and is_inside_tree():
		_pending_spawn = true
		get_tree().create_timer(0.6).timeout.connect(fill)


## Fills every empty station from the fog.
func fill(animate := true) -> void:
	_pending_spawn = false
	for i in cars.size():
		if not _occupied(cars[i]):
			spawn_car(i, &"", [], null, animate)


# --- Wrecker arms --------------------------------------------------------------------------

## Arms stand on the far side of the belt, facing across it, head station first.
func arm_mount(i: int) -> Transform3D:
	var b: Dictionary = bays[i]
	return Transform3D(Basis.IDENTITY, b.pos + Vector3(0, 0, -AssemblyLine.BELT_HALF_W - 1.6))


# --- Gofers ---------------------------------------------------------------------------------

func gofer_home(i: int) -> Vector3:
	return Vector3(4.5 + i * 0.9, 0, ISLAND_Z - 2.4)


## Gofers cross the belt only in the gaps between stations, never through a car.
func gofer_route(from: Vector3, dest: Vector3) -> Array[Vector3]:
	var a := to_local(from)
	var d := to_local(dest)
	var pts: Array[Vector3] = []
	var lane := AssemblyLine.BELT_HALF_W + 0.9
	if signf(a.z) != signf(d.z) and (absf(a.z) < 6.0 or absf(d.z) < 6.0):
		var gaps := [20.0, 10.0, 0.0, -10.0, -20.0]
		var best: float = gaps[0]
		for g in gaps:
			if absf(g - (a.x + d.x) / 2.0) < absf(best - (a.x + d.x) / 2.0):
				best = g
		pts.append(Vector3(a.x, 0, signf(a.z) * lane))
		pts.append(Vector3(best, 0, signf(a.z) * lane))
		pts.append(Vector3(best, 0, signf(d.z) * lane))
	pts.append(d)
	var out: Array[Vector3] = []
	for p in pts:
		out.append(to_global(p) * Vector3(1, 0, 1))
	return out


# --- Save ----------------------------------------------------------------------------------

func get_save_state() -> Dictionary:
	var saved := []
	for c in cars:
		saved.append(c.save_state() if _valid(c) and c.def.id != &"speaker_box" else null)
	var d := {"bays": saved}
	d.merge(_save_extra())
	return d


## Cars on a far line, sliding along for ever and wrapping round in the fog.
class FarFlow extends Node3D:
	var speed := 1.5
	var cars: Array[Node3D] = []

	func _process(delta: float) -> void:
		for c in cars:
			c.position.x += speed * delta
			if c.position.x > Assembly.FLOOR_HALF:
				c.position.x -= Assembly.FLOOR_HALF * 2.0
