class_name Workshop
extends Node3D
## Area 1: the Workshop. Builds the grey-box room, the bays, the Chute and the props,
## and owns saving/restoring the world.

const CAR_PATHS := {&"hatchback": "res://data/cars/hatchback.tres", &"saloon": "res://data/cars/saloon.tres",
	&"ute": "res://data/cars/ute.tres",
	&"old_saloon": "res://data/cars/old_saloon.tres", &"old_ute": "res://data/cars/old_ute.tres",
	&"line_saloon": "res://data/cars/line_saloon.tres", &"line_ute": "res://data/cars/line_ute.tres"}
const BAYS := [Vector3(-6, 0, -3), Vector3(0, 0, -3), Vector3(6, 0, -3)]
const RESPAWN_DELAY := 4.0
const CAR_COLORS := [Color(0.55, 0.22, 0.16), Color(0.25, 0.33, 0.45), Color(0.62, 0.5, 0.2),
	Color(0.35, 0.4, 0.28), Color(0.62, 0.58, 0.5), Color(0.3, 0.3, 0.32)]

## Where each area's hallway leaves the Workshop. pos: the doorway's centre on the wall's
## outer face; yaw: turns local -Z to point out of the room; turn: which way the hallway
## bends (+1 = the doorway's local +X); leg: metres straight out before the bend. The slots
## are laid out so no two hallways (or the backrooms hallway behind the left roller door,
## x -10..-2, z < -8) overlap. Every area's own end bends the same way (see Passage).
const DOOR_SLOTS := {
	&"back_lot": {"pos": Vector3(-10.2, 0, -4.0), "yaw": PI / 2, "turn": 1.0, "leg": 4.0},
	&"showroom": {"pos": Vector3(-10.2, 0, 5.5), "yaw": PI / 2, "turn": -1.0, "leg": 7.0},
	&"wash_bay": {"pos": Vector3(-4.0, 0, 8.2), "yaw": PI, "turn": 1.0, "leg": 8.0},
	&"quarters": {"pos": Vector3(3.9, 0, 8.2), "yaw": PI, "turn": -1.0, "leg": 4.0},
	&"undercroft": {"pos": Vector3(10.2, 0, -5.5), "yaw": -PI / 2, "turn": -1.0, "leg": 8.0},
	&"pipeworks": {"pos": Vector3(10.2, 0, 5.5), "yaw": -PI / 2, "turn": 1.0, "leg": 8.0},
	&"assembly": {"pos": Vector3(3.2, 0, -8.2), "yaw": 0.0, "turn": 1.0, "leg": 4.0},
}

## Half width and height of the opening behind the middle roller door.
const MOUTH := Vector2(2.15, 3.8)

const CONCRETE := Color(0.42, 0.41, 0.38)
const WALL_UPPER := Color(0.66, 0.63, 0.52)
const WALL_LOWER := Color(0.3, 0.38, 0.34)
const WOOD := Color(0.45, 0.33, 0.22)
const STEEL := Color(0.36, 0.37, 0.38)

## Set false in tests to skip the save file and the intro.
var use_save := true
## Where this world loads its save from (tests point this elsewhere).
var save_path := "user://save.json"
var player: Player
var hud: Hud
var chute: Chute
var shop_terminal: WorkshopProps.ShopTerminal
var cars: Array = [null, null, null]
var gofers: Array[Gofer] = []
## Area 2, built far off and reached through the door behind the parts shelf.
var back_lot: BackLot
## Areas 3 onwards (WreckArea), in play order. Each is built far off and reached by an AreaDoor.
var areas: Array[WreckArea] = []
## Area id -> Passage (the hallway from the Workshop to that area).
var passages: Dictionary = {}
## Gofer routing between areas.
var gofer_net: GoferNet
var _fade: ColorRect
## Sky/fog/grade per area, blended down the hallways.
var looks: AreaLooks
## The middle roller door and the wall behind it, which go when the mouth opens.
var middle_door: Node3D
var _last_player_area: StringName = &"workshop"

## Every Workshop's areas and hallways, for the static area_id_at(): [Rect2 (world XZ), id].
static var _area_zones: Array = []
static var _passage_list: Array = []


func _ready() -> void:
	add_to_group(&"world")
	_build_environment()
	_build_room()
	_build_props()
	_area_zones.clear()
	_passage_list.clear()
	gofer_net = GoferNet.new(self)
	player = Player.new()
	player.name = "Player"
	add_child(player)
	player.position = Vector3(0, 0.05, 5)
	hud = Hud.new()
	add_child(hud)
	hud.bind_player(player)
	hud.new_game_requested.connect(new_game)
	shop_terminal.opened.connect(hud.open_shop)
	var post := CanvasLayer.new()
	post.layer = 1
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/retro_post.gdshader")
	rect.material = sm
	post.add_child(rect)
	add_child(post)
	var ambience := WorkshopAmbience.new()
	ambience.name = "Ambience"
	add_child(ambience)
	add_child(WorkshopHorror.new(self))
	_build_fade()
	GameState.item_bought.connect(func(_id): sync_gofers())
	var save := GameState.load_game(save_path) if use_save else {}
	if save.has("world"):
		_restore_world(save.world)
	else:
		if use_save:
			GameState.reset()
		var colors := CAR_COLORS.duplicate()
		colors.shuffle()
		for i in BAYS.size():
			spawn_car(i, [], colors[i], false)
		if use_save:
			create_tween().tween_interval(1.2).finished.connect(func():
				if not GameState.shift_active and GameState.day == 1 and get_node("Takeover").throat == null:
					Prop.event("intro"))
	var takeover := preload("res://scripts/world/takeover.gd").new()
	takeover.name = "Takeover"
	add_child(takeover)
	if use_save and not save.has("world"):
		GameState.save_game(save_path)  # day 1, before the first shift: what a failure reloads
	sync_gofers()
	GameState.shift_started.connect(_on_shift_started)
	if use_save:
		Playtest.watch(self)
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	_area_zones.clear()
	_passage_list.clear()


func _on_shift_started(_day: int) -> void:
	player.last_work_time = GameState.play_time


# --- Cars -------------------------------------------------------------------------

## Any car in data/cars/<id>.tres; unknown ids fall back to the hatchback.
func car_def(id: StringName) -> CarDef:
	var path: String = CAR_PATHS.get(id, "res://data/cars/%s.tres" % id)
	return load(path if ResourceLoader.exists(path) else CAR_PATHS[&"hatchback"])


# Every replacement is drawn from the current intake. Never replace unfinished work.
const INTAKE := [
	[&"hatchback"], [&"saloon", &"ute"], [&"demo_saloon", &"demo_ute"],
	[&"estate", &"pickup"], [&"staff_saloon", &"staff_ute"], [&"old_saloon", &"old_ute"],
	[&"boiler_saloon", &"boiler_ute"], [&"line_saloon", &"line_ute"]
]


## Alternates the current intake's models by order of arrival. Counting by bay and shells
## crushed sent the same model every time when the player worked just two bays.
func next_model() -> StringName:
	var tier := mini(GameState.quota_index / 2, INTAKE.size() - 1)
	var options: Array = INTAKE[tier]
	return options[GameState.get_stat(&"arrivals") % options.size()]


func spawn_car(bay: int, removed: Array = [], color: Variant = null, rise: bool = true, model: StringName = &"") -> Car:
	var car := Car.new()
	car.name = "Car%d" % bay
	add_child(car)
	car.position = BAYS[bay]
	car.rotation.y = PI / 2
	if model == &"":
		model = next_model()
		GameState.stats[&"arrivals"] = GameState.get_stat(&"arrivals") + 1
	car.build(car_def(model), removed, color if color is Color else CAR_COLORS.pick_random())
	tag_parts(car, &"workshop")
	if has_node("Takeover"):
		car.infest(get_node("Takeover").stage)
	car.crushed.connect(_on_car_crushed.bind(bay))
	cars[bay] = car
	if rise:
		car.position.y = -1.6
		var tw := car.create_tween()
		tw.tween_property(car, "position:y", 0.0, 2.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		Sfx.play_3d(&"car_rise", BAYS[bay], -6.0, 1.0, 0.05)
	return car


## Marks a car's parts with the area they came from, so the Chute credits that area.
static func tag_parts(car: Car, area: StringName) -> void:
	for id in car.parts:
		var p = car.parts[id]
		if p is Part:
			p.set_meta(&"area", area)


func _on_car_crushed(_car: Car, bay: int) -> void:
	cars[bay] = null
	if is_inside_tree():
		get_tree().create_timer(RESPAWN_DELAY).timeout.connect(func():
			if cars[bay] == null and not (bay == 1 and GameState.all_quotas_done()):
				spawn_car(bay))


# --- Gofers ------------------------------------------------------------------------

func sync_gofers() -> void:
	GameState.sync_fleet()
	while gofers.size() < GameState.active_fleet_size():
		var unit := Gofer.new()
		unit.name = "Gofer%d" % (gofers.size() + 1)
		unit.workshop = self
		add_child(unit)
		unit.home = gofer_home(gofers.size())
		unit.global_position = unit.home
		unit.rotation.y = PI
		gofers.append(unit)
	for i in gofers.size():
		gofers[i].configure(i, GameState.fleet[i])


## Where Gofer i parks between shifts: rows along the front wall, east of the Chute.
func gofer_home(i: int) -> Vector3:
	return Vector3(-4.4 + (i % 8) * 0.8, 0, 6.8 - (i / 8) * 0.9)


func gofer_drop_point() -> Vector3:
	return chute.global_position + chute.global_basis * Vector3(0, 0, 1.75)


## Workshop routing: along the aisle in front of the bays, so Gofers don't drive through cars.
func gofer_route(from: Vector3, dest: Vector3) -> Array[Vector3]:
	const AISLE_Z := 1.2
	var out: Array[Vector3] = []
	if from.z < AISLE_Z - 0.3 and absf(from.x - dest.x) > 0.5:
		out.append(Vector3(from.x, 0, AISLE_Z))
	if dest.z < AISLE_Z - 0.3 and absf(from.x - dest.x) > 0.5:
		out.append(Vector3(dest.x, 0, AISLE_Z))
	out.append(Vector3(dest.x, 0, dest.z))
	return out


## True if a position is inside the Workshop's walls.
func owns_point(pos: Vector3) -> bool:
	var l := to_local(pos)
	return absf(l.x) <= 10.0 and absf(l.z) <= 8.0


## Returns pos moved out beside the car if it is inside a car's footprint, else pos.
func clear_of_cars(pos: Vector3) -> Vector3:
	for i in BAYS.size():
		var car = cars[i]
		if car == null or not is_instance_valid(car) or car.is_crushed:
			continue
		var b: Vector3 = BAYS[i]
		if absf(pos.x - b.x) < 1.05 and absf(pos.z - b.z) < 2.2:
			var local: Vector3 = car.to_local(pos)
			var side := signf(local.z) if absf(local.z) > 0.01 else 1.0
			local.z = side * (Part.POP_SIDE_DISTANCE + 0.1)
			var out: Vector3 = car.to_global(local)
			out.y = pos.y
			return out
	return pos


## True if a floor position is under one of the bay cars, where a Gofer can't reach.
func is_inside_car_footprint(pos: Vector3) -> bool:
	for i in BAYS.size():
		if cars[i] == null:
			continue
		var b: Vector3 = BAYS[i]
		if absf(pos.x - b.x) < 1.05 and absf(pos.z - b.z) < 2.2:
			return true
	return false


# --- Save / load ----------------------------------------------------------------------

func get_save_state() -> Dictionary:
	var bays := []
	for c in cars:
		bays.append(c.save_state() if c != null and is_instance_valid(c) and not c.is_crushed else null)
	var loose := []
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		if p.consumed or not is_instance_valid(p):
			continue
		var pos: Vector3 = p.global_position
		var q: Quaternion = p.global_basis.get_rotation_quaternion()
		if p.held:
			pos = player.global_position + Vector3(0, 1.0, 0)
		loose.append({"car": String(p.car_def_id), "part": String(p.def.id), "area": String(p.get_meta(&"area", &"workshop")),
			"pos": [pos.x, pos.y, pos.z], "rot": [q.x, q.y, q.z, q.w]})
	var d := {"player": player.get_save_state(), "bays": bays, "loose": loose}
	for a in areas:
		d[String(a.area_id)] = a.get_save_state()
	# The tunnel is gone by the time a save is loaded, so start in the room instead.
	if not owns_point(player.global_position):
		d["player"] = {"pos": [0, 0.05, 5], "yaw": 0.0, "pitch": 0.0}
	return d


func _restore_world(w: Dictionary) -> void:
	var bays: Array = w.get("bays", [])
	for i in BAYS.size():
		var b = bays[i] if i < bays.size() else null
		if b == null:
			spawn_car(i, [], null, false)
		else:
			spawn_car(i, b.get("removed", []), Color.html(b.get("color", "8c3829")), false, StringName(b.car))
	for l in w.get("loose", []):
		var cd := car_def(StringName(l.car))
		var pd := cd.get_part(StringName(l.part))
		if pd == null:
			continue
		var p := Part.create(pd, CAR_COLORS[0], cd.id)
		p.set_meta(&"area", StringName(l.get("area", "workshop")))
		add_child(p)
		p.global_position = Vector3(l.pos[0], l.pos[1], l.pos[2])
		p.quaternion = Quaternion(l.rot[0], l.rot[1], l.rot[2], l.rot[3])
		p.make_loose()
	if w.has("player"):
		player.apply_save_state(w.player)


func new_game() -> void:
	GameState.delete_save()
	GameState.reset()
	Prop.clear()
	get_tree().reload_current_scene()


# --- Areas 3+ ---------------------------------------------------------------------------
# Each area thread adds its WreckArea in _add_areas() and its horror in _add_area_horror().
# World placement: Back Lot x < -140, Wash Bay z < -140, Undercroft x > 140, Assembly z > 140.

func _add_areas() -> void:
	# Area 3, the Showroom:
	add_area(Showroom.new())
	# Area 4, the Wash Bay:
	add_area(WashBay.new())

	# Area 5, the Staff Quarters:
	add_area(Quarters.new())
	# Area 6, the Undercroft:
	add_area(Undercroft.new())
	# Area 7, the Pipeworks:
	add_area(Pipeworks.new())
	# Area 8, the Assembly:
	add_area(Assembly.new())
	pass


func _add_area_horror() -> void:
	# Area 3, the Showroom:
	add_child(ShowroomHorror.new(self, get_area(&"showroom")))
	# Area 4, the Wash Bay:
	add_child(WashBayHorror.new(self, get_area(&"wash_bay")))

	# Area 5, the Staff Quarters:
	add_child(QuartersHorror.new(self, get_area(&"quarters")))
	# Area 6, the Undercroft:
	add_child(UndercroftHorror.new(self, get_area(&"undercroft")))
	# Area 7, the Pipeworks:
	add_child(PipeworksHorror.new(self, get_area(&"pipeworks")))
	# Area 8, the Assembly:
	add_child(AssemblyHorror.new(self, get_area(&"assembly")))
	pass


## Adds an area (call from _add_areas, in play order) and builds its hallway from the
## Workshop if it has a door slot (DOOR_SLOTS) and an entrance.
func add_area(a: WreckArea) -> WreckArea:
	a.workshop = self
	add_child(a)
	areas.append(a)
	register_area(a.area_id, a.bounds)
	if looks:  # areas added after the Workshop is built (tests)
		looks.add_look(a.area_id, a.env, a.grade, [a.key_light] if a.key_light else [])
	if DOOR_SLOTS.has(a.area_id) and a.has_entrance:
		add_passage(a.area_id, a.to_global_xf(a.entrance), a.display_name.to_upper().trim_prefix("THE "), a.key_id, a.entrance_leg)
	return a


## Claims a rectangle of the world (XZ) for an area, for area_at().
func register_area(id: StringName, rect: Rect2) -> void:
	_area_zones.append([rect, id])


## Builds the hallway from the area's door slot in the Workshop to `entrance` (world; the
## area's doorway, local -Z pointing out of the area). Returns the Passage.
func add_passage(id: StringName, entrance: Transform3D, label: String, key: StringName, far_leg := Passage.DEFAULT_LEG) -> Passage:
	var slot: Dictionary = DOOR_SLOTS[id]
	var near := Transform3D(Basis(Vector3.UP, slot.yaw), slot.pos)
	var p := Passage.new().setup(self, id, near, slot.turn, slot.leg, entrance, far_leg)
	p.display_name = label
	p.key_id = key
	add_child(p)
	passages[id] = p
	_passage_list.append(p)
	return p


func get_area(id: StringName) -> WreckArea:
	for a in areas:
		if a.area_id == id:
			return a
	return null


## Which area a world position is in: &"workshop", &"back_lot", an area's id, or &"passage"
## for the hallways between them (which use the Workshop's sky and sound).
func area_at(pos: Vector3) -> StringName:
	return area_id_at(pos)


static func area_id_at(pos: Vector3) -> StringName:
	for p in _passage_list:
		if is_instance_valid(p) and p.contains(pos):
			return &"passage"
	var xz := Vector2(pos.x, pos.z)
	for z in _area_zones:
		if (z[0] as Rect2).has_point(xz):
			return z[1]
	# Fallback when no Workshop is built (some tests): the old fixed placement.
	if pos.x < -140.0 and pos.z < -140.0:
		return &"showroom"
	if pos.x > 140.0 and pos.z < -140.0:
		return &"quarters"
	if pos.x > 140.0 and pos.z > 140.0:
		return &"pipeworks"
	if pos.x < -140.0:
		return &"back_lot"
	if pos.z < -140.0:
		return &"wash_bay"
	if pos.x > 140.0:
		return &"undercroft"
	if pos.z > 140.0:
		return &"assembly"
	return &"workshop"


## Where the player is now (see area_at).
func player_area() -> StringName:
	return area_at(player.global_position) if player else &"workshop"


## Matches sky, light, grade and ambience to where the player is. The Back Lot goes first:
## it resets everything to the Workshop's unless the player is in the yard.
func sync_areas() -> void:

	for a in areas:
		a.sync_player_area()
	if looks:
		looks.update()


## Every area's sky, fog, grade and key lights, for AreaLooks (which blends them down the
## hallways). The Workshop's own look is the post shader's grade as it is now.
func _build_looks() -> void:
	looks = AreaLooks.new(self)
	add_child(looks)
	var we := world_environment()
	looks.add_look(&"workshop", we.environment if we else Environment.new())

	for a in areas:
		looks.add_look(a.area_id, a.env, a.grade, [a.key_light] if a.key_light else [])
	looks.update()


## The Workshop's own Environment (not the hallway blend that may be showing).
func base_environment() -> Environment:
	return looks.env_of(&"workshop") if looks else (world_environment().environment if world_environment() else null)


## Moves the player to a world position with a short fade, then syncs the areas.
func travel(pos: Vector3, yaw: float, on_arrive: Callable = Callable()) -> void:
	if player == null or _fade.visible:
		return
	player.input_enabled = false
	Sfx.play_3d(&"door_rattle", player.global_position, -6.0, 0.9)
	_fade.visible = true
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.35)
	tw.tween_callback(func():
		player.global_position = pos
		player.rotation.y = yaw
		player.velocity = Vector3.ZERO
		sync_areas()
		Sfx.play_3d(&"door_rattle", player.global_position, -8.0, 0.8))
	tw.tween_interval(0.25)
	tw.tween_property(_fade, "color:a", 0.0, 0.45)
	tw.tween_callback(func():
		_fade.visible = false
		player.input_enabled = true
		if on_arrive.is_valid():
			on_arrive.call())


func _build_fade() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.visible = false
	layer.add_child(_fade)


func world_environment() -> WorldEnvironment:
	for c in get_children():
		if c is WorldEnvironment:
			return c
	return null


## The retro_post shader's material (for per-area grades).
func post_material() -> ShaderMaterial:
	for c in get_children():
		if c is CanvasLayer:
			for r in c.get_children():
				if r is ColorRect and r.material is ShaderMaterial and String(r.material.shader.resource_path).ends_with("retro_post.gdshader"):
					return r.material
	return null


# --- Room ------------------------------------------------------------------------------
# Art direction: a normal, slightly tired two-bay... three-bay garage under warm fluorescent
# light (see the plan's Workshop palette). Low-poly shapes, 64-128 px textures, nothing glossy.

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.028, 0.02)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.52, 0.36)
	env.ambient_light_energy = 0.4
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.1
	env.fog_enabled = true
	env.fog_light_color = Color(0.3, 0.26, 0.17)
	env.fog_density = 0.03
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _build_room() -> void:
	var W := 10.0
	var D := 8.0
	var H := 5.0
	var wall := Art.surface("wall")
	var wall_lower := Art.surface("wall_lower")
	var trim := Art.paint(Color(0.2, 0.28, 0.24), "painted_metal", 3.0)
	Art.solid(self, Vector3(0, -0.1, 0), Vector3(W * 2, 0.2, D * 2), Art.surface("concrete"))
	Art.solid(self, Vector3(0, H + 0.1, 0), Vector3(W * 2, 0.2, D * 2), Art.surface("ceiling"))
	for w in [[Vector3(0, H / 2, -D - 0.1), true], [Vector3(0, H / 2, D + 0.1), true],
			[Vector3(-W - 0.1, H / 2, 0), false], [Vector3(W + 0.1, H / 2, 0), false]]:
		var c: Vector3 = w[0]
		var along_x: bool = w[1]
		var half := W if along_x else D
		if along_x and c.z < 0.0:
			# The middle doorway is its own piece, so it can go.
			_wall_piece(c, true, -W, -MOUTH.x, 0.0, H, wall, wall_lower, trim)
			_wall_piece(c, true, MOUTH.x, W, 0.0, H, wall, wall_lower, trim)
			_wall_piece(c, true, -MOUTH.x, MOUTH.x, MOUTH.y, H, wall, null, trim)
			continue
		_wall_piece(c, along_x, -half, half, 0.0, H, wall, wall_lower, trim)
	middle_door = Node3D.new()
	middle_door.name = "MiddleDoor"
	add_child(middle_door)
	Art.banded(middle_door, Vector3(0, MOUTH.y / 2, -D - 0.1), Vector3(MOUTH.x * 2, MOUTH.y, 0.2), wall, wall_lower, 1.3)
	Art.box(middle_door, Vector3(0, 1.3, -D - 0.1), Vector3(MOUTH.x * 2, 0.05, 0.32), trim)
	_build_roof(W, D, H)
	# Roller doors behind each bay. They don't open.
	var door := Art.surface("roller_door")
	var housing := Art.paint(Color(0.32, 0.33, 0.32), "painted_metal", 2.0)
	var rail := Art.paint(Color(0.78, 0.58, 0.12), "painted_metal", 3.0)
	for x in [-6.0, 0.0, 6.0]:
		var host: Node3D = middle_door if x == 0.0 else self
		Art.box(host, Vector3(x, 1.75, -D + 0.05), Vector3(3.2, 3.5, 0.08), door)
		Art.box(host, Vector3(x, 0.04, -D + 0.1), Vector3(3.2, 0.08, 0.1), Art.surface("rubber"))
		Art.box(host, Vector3(x, 3.75, -D + 0.22), Vector3(3.6, 0.5, 0.4), housing)
		Art.cylinder(host, Vector3(x, 3.75, -D + 0.22), 0.26, 3.5, housing, 8, Vector3(0, 0, PI / 2))
		Art.box(host, Vector3(x - 1.7, 1.75, -D + 0.08), Vector3(0.12, 3.5, 0.15), rail)
		Art.box(host, Vector3(x + 1.7, 1.75, -D + 0.08), Vector3(0.12, 3.5, 0.15), rail)
		# Pull handle and a padlocked bottom latch.
		Art.box(host, Vector3(x, 0.5, -D + 0.12), Vector3(0.3, 0.04, 0.05), Art.surface("steel"))
		Art.box(host, Vector3(x + 1.2, 0.22, -D + 0.13), Vector3(0.12, 0.16, 0.06), Art.surface("steel_dark"))
		# Hazard strip on the floor in front of the door.
		Art.box(self, Vector3(x, 0.004, -D + 0.45), Vector3(3.2, 0.01, 0.3), Art.surface("hazard"))
	# Bay lines and oil stains.
	var yellow := Art.surface("yellow_line")
	var stain := Art.surface("oil_stain")
	var rng := RandomNumberGenerator.new()
	rng.seed = 758
	for b in BAYS:
		for sx in [-1.5, 1.5]:
			Art.box(self, b + Vector3(sx, 0.005, 0), Vector3(0.1, 0.01, 5.4), yellow)
		for i in 3:
			var size := rng.randf_range(0.6, 1.4)
			Art.floor_decal(self, b + Vector3(rng.randf_range(-0.7, 0.7), 0.012 + i * 0.001, rng.randf_range(-1.6, 1.6)),
				Vector2(size, size * rng.randf_range(0.6, 1.0)), stain, rng.randf() * TAU)
	# A floor drain in the middle of the room.
	Art.box(self, Vector3(0, 0.006, 2.4), Vector3(0.5, 0.01, 0.5), Art.surface("grille"))
	# High windows letting in flat daylight.
	var window := Art.surface("window")
	var frame := Art.surface("steel_dark")
	for z in [-5.0, -1.0, 3.0]:
		for side in [-1.0, 1.0]:
			var x: float = side * (W - 0.03)
			Art.quad(self, Vector3(x, 3.9, z), Vector2(2.2, 0.9), window, Vector3(0, -side * PI / 2, 0))
			Art.box(self, Vector3(x, 3.42, z), Vector3(0.18, 0.06, 2.4), frame)
	# Fluorescent fixtures and their lights.
	for x in [-6.0, 0.0, 6.0]:
		for z in [-3.0, 3.5]:
			var flicker: bool = x == 6.0 and z == 3.5
			var tube_mat: Material = Art.surface("tube")
			if flicker:
				tube_mat = (tube_mat as ShaderMaterial).duplicate()
			Art.box(self, Vector3(x, H - 0.25, z), Vector3(0.3, 0.08, 2.5), Art.surface("steel"))
			Art.box(self, Vector3(x, H - 0.31, z), Vector3(0.12, 0.05, 2.35), tube_mat)
			for dz in [-1.0, 1.0]:
				Art.box(self, Vector3(x, H - 0.1, z + dz), Vector3(0.02, 0.25, 0.02), Art.surface("steel_dark"))
			var light := OmniLight3D.new()
			light.position = Vector3(x, H - 0.6, z)
			light.light_color = Color(1.0, 0.88, 0.62)
			light.light_energy = 1.6
			light.omni_range = 9.0
			light.omni_attenuation = 1.3
			light.shadow_enabled = (z < 0.0)
			add_child(light)
			if flicker:
				_add_flicker(light, tube_mat)


func _near_side_slot(x: float, z: float) -> bool:
	for id in DOOR_SLOTS:
		var p: Vector3 = DOOR_SLOTS[id].pos
		if absf(p.x - x) < 0.3 and absf(p.z - z) < 1.0:
			return true
	return false


## Takes the middle roller door out of the way, or puts it back.
func open_middle_door(open: bool) -> void:
	middle_door.visible = not open
	for c in middle_door.get_children():
		if c is StaticBody3D:
			c.collision_layer = 0 if open else Greybox.LAYER_WORLD


## One stretch of wall from a to b along the wall, between heights y0 and y1, with the
## lower band and its trim when it reaches the floor.
func _wall_piece(c: Vector3, along_x: bool, a: float, b: float, y0: float, y1: float, wall: Material, band: Material, trim: Material) -> void:
	if b - a < 0.01:
		return
	var mid := (a + b) / 2
	var pos := Vector3(mid, (y0 + y1) / 2, c.z) if along_x else Vector3(c.x, (y0 + y1) / 2, mid)
	var size := Vector3(b - a, y1 - y0, 0.2) if along_x else Vector3(0.2, y1 - y0, b - a)
	if band == null or y0 > 0.0:
		Art.solid(self, pos, size, wall)
		return
	Art.banded(self, pos, size, wall, band, 1.3)
	var thick := Vector3(0, 0, 0.08) if along_x else Vector3(0.08, 0, 0)
	var trim_size := size + thick * 1.5
	trim_size.y = 0.05
	Art.box(self, Vector3(pos.x, 1.3, pos.z), trim_size, trim)


## Fills the doorway of any slot whose area isn't in the game (yet).
func _plug_unused_slots() -> void:
	for id in DOOR_SLOTS:
		if passages.has(id):
			continue
		var slot: Dictionary = DOOR_SLOTS[id]
		var xf := Transform3D(Basis(Vector3.UP, slot.yaw), slot.pos)
		var plug := Art.solid(self, Vector3.ZERO, Vector3(AreaDoor.DOORWAY_W + 0.02, AreaDoor.DOORWAY_H, 0.2), Art.surface("wall"))
		plug.name = "DoorPlug" + String(id).to_pascal_case()
		plug.transform = xf * Transform3D(Basis(), Vector3(0, AreaDoor.DOORWAY_H / 2, 0.1))
		var band := Art.box(plug, Vector3(0, 0.65 - AreaDoor.DOORWAY_H / 2, 0.0), Vector3(AreaDoor.DOORWAY_W + 0.02, 1.3, 0.28), Art.surface("wall_lower"))
		band.name = "Band"


func _build_roof(W: float, D: float, H: float) -> void:
	# Steel portal trusses across the room and purlins along it.
	var beam := Art.paint(Color(0.36, 0.3, 0.22), "painted_metal", 2.0)
	for z in [-6.0, -2.0, 2.0, 6.0]:
		Art.box(self, Vector3(0, H - 0.18, z), Vector3(W * 2, 0.3, 0.16), beam)
		for side in [-1.0, 1.0]:
			if _near_side_slot(side * (W + 0.2), z):
				continue  # a doorway is here; the beam ends at the eaves
			Art.box(self, Vector3(side * (W - 0.1), H / 2, z), Vector3(0.2, H, 0.2), beam)
	for x in [-7.5, -2.5, 2.5, 7.5]:
		Art.box(self, Vector3(x, H - 0.05, 0), Vector3(0.1, 0.1, D * 2), beam)
	# Conduit running along the back and side walls.
	var conduit := Art.surface("steel_dark")
	Art.cylinder(self, Vector3(0, 4.45, -D + 0.12), 0.03, W * 2, conduit, 6, Vector3(0, 0, PI / 2))
	for side in [-1.0, 1.0]:
		Art.cylinder(self, Vector3(side * (W - 0.12), 4.45, 0), 0.03, D * 2, conduit, 6, Vector3(PI / 2, 0, 0))


## One tube that dims and stutters now and then. Never off for long: it's still a normal workshop.
func _add_flicker(light: OmniLight3D, tube: ShaderMaterial) -> void:
	var base := light.light_energy
	var t := Timer.new()
	t.wait_time = 7.0
	t.autostart = true
	add_child(t)
	t.timeout.connect(func():
		t.wait_time = randf_range(6.0, 16.0)
		var tw := create_tween()
		for i in randi_range(2, 5):
			var e := randf_range(0.05, 0.5)
			tw.tween_callback(func():
				light.light_energy = base * e
				tube.set_shader_parameter("emission_energy", 4.0 * e))
			tw.tween_interval(randf_range(0.03, 0.12))
			tw.tween_callback(func():
				light.light_energy = base
				tube.set_shader_parameter("emission_energy", 4.0))
			tw.tween_interval(randf_range(0.04, 0.2)))


func _build_props() -> void:
	var D := 8.0
	var W := 10.0
	# The Chute on the front wall, facing into the room.
	chute = Chute.new()
	chute.name = "Chute"
	add_child(chute)
	chute.position = Vector3(-6.5, 0, D)
	chute.rotation.y = PI
	var chute_light := OmniLight3D.new()
	chute_light.position = Vector3(-6.5, 3.2, D - 1.6)
	chute_light.light_color = Color(1.0, 0.72, 0.4)
	chute_light.light_energy = 1.3
	chute_light.omni_range = 4.0
	add_child(chute_light)
	# Quota board.
	var board := WorkshopProps.QuotaBoard.new()
	board.name = "QuotaBoard"
	add_child(board)
	board.position = Vector3(-1.5, 2.3, D - 0.02)
	board.rotation.y = PI
	# Time clock and its card rack.
	var clock := WorkshopProps.TimeClock.new()
	clock.name = "TimeClock"
	add_child(clock)
	clock.position = Vector3(1.8, 1.45, D - 0.02)
	clock.rotation.y = PI
	var rack := Art.paint(Color(0.55, 0.5, 0.38), "painted_metal", 4.0)
	Art.box(self, Vector3(2.4, 1.3, D - 0.05), Vector3(0.35, 0.8, 0.06), rack)
	for i in 5:
		Art.box(self, Vector3(2.4 + (i % 2) * 0.05 - 0.05, 1.05 + i * 0.12, D - 0.09), Vector3(0.12, 0.16, 0.01), Greybox.mat(Color(0.86, 0.82, 0.7), 0.0, false))
	# Front-right workbench with the catalogue terminal.
	_bench(Vector3(6.5, 0.45, D - 0.5), Vector3(2.6, 0.9, 0.9))
	shop_terminal = WorkshopProps.ShopTerminal.new()
	shop_terminal.name = "ShopTerminal"
	add_child(shop_terminal)
	shop_terminal.position = Vector3(6.5, 0.9, D - 0.55)
	shop_terminal.rotation.y = PI
	# Right wall bench: radio, kettle, mugs, calendar.
	_bench(Vector3(W - 0.5, 0.45, 2.5), Vector3(0.9, 0.9, 3.2))
	_radio(Vector3(W - 0.5, 1.02, 1.6))
	Art.cylinder(self, Vector3(W - 0.5, 1.03, 3.1), 0.09, 0.24, Greybox.mat(Color(0.88, 0.88, 0.85)), 8, Vector3.ZERO, 0.07)  # kettle
	Art.box(self, Vector3(W - 0.5, 1.17, 3.1), Vector3(0.06, 0.03, 0.14), Art.surface("plastic_dark"))
	for i in 3:
		Art.cylinder(self, Vector3(W - 0.4, 0.95, 2.4 + i * 0.15), 0.04, 0.1, Greybox.mat([Color(0.7, 0.2, 0.2), Color(0.9, 0.9, 0.85), Color(0.2, 0.4, 0.6)][i]), 8)
	Art.quad(self, Vector3(W - 0.02, 2.2, 2.5), Vector2(0.6, 0.9), Art.surface("calendar"), Vector3(0, -PI / 2, 0))
	# Left wall: the parts shelf (it slides aside for the Back Lot door) and a workbench.
	var parts_shelf := Node3D.new()
	parts_shelf.name = "PartsShelf"
	add_child(parts_shelf)
	var shelf := Art.paint(Color(0.24, 0.36, 0.52), "painted_metal", 3.0)
	for y in [0.4, 1.2, 2.0, 2.8]:
		Art.solid(parts_shelf, Vector3(-W + 0.4, y, -4.0), Vector3(0.7, 0.06, 3.6), shelf)
	for z in [-5.8, -2.2]:
		Art.solid(parts_shelf, Vector3(-W + 0.4, 1.5, z), Vector3(0.7, 3.0, 0.08), shelf)
	# Solid back sheet: hides the Back Lot door and stops anyone reaching it between the shelves.
	var back := Art.solid(parts_shelf, Vector3(-W + 0.16, 1.5, -4.0), Vector3(0.04, 3.0, 3.6), Art.paint(Color(0.2, 0.3, 0.44), "painted_metal", 3.0))
	back.name = "BackSheet"
	var card := Art.surface("cardboard")
	for i in 9:
		var h := 0.22 + (i * 37 % 7) * 0.02
		Art.box(parts_shelf, Vector3(-W + 0.4, 0.43 + (i % 3) * 0.8 + h / 2, -5.4 + i * 0.4), Vector3(0.45, h, 0.32), card)
	Art.cylinder(parts_shelf, Vector3(-W + 0.4, 2.98, -3.0), 0.12, 0.3, Art.paint(Color(0.15, 0.3, 0.6), "painted_metal"), 8)  # oil can
	_bench(Vector3(-W + 0.5, 0.45, 3.0), Vector3(0.9, 0.9, 3.0))
	Art.box(self, Vector3(-W + 0.05, 1.8, 3.0), Vector3(0.02, 1.2, 2.6), Art.surface("pegboard"))
	var steel := Art.surface("steel")
	for i in 6:
		# Spanners on the pegboard, smallest to largest.
		var l := 0.16 + i * 0.03
		Art.box(self, Vector3(-W + 0.05, 1.55 + l / 2, 2.0 + i * 0.22), Vector3(0.02, l, 0.035), steel)
		Art.box(self, Vector3(-W + 0.05, 1.55 + l + 0.02, 2.0 + i * 0.22), Vector3(0.02, 0.04, 0.07), steel)
	Art.box(self, Vector3(-W + 0.06, 2.2, 3.5), Vector3(0.04, 0.05, 0.35), Art.paint(Color(0.7, 0.15, 0.1), "painted_metal"))  # hammer head...
	Art.box(self, Vector3(-W + 0.06, 2.05, 3.5), Vector3(0.03, 0.3, 0.04), Art.surface("wood"))
	# Vice on the bench.
	Art.box(self, Vector3(-W + 0.75, 1.0, 4.1), Vector3(0.22, 0.14, 0.18), Art.paint(Color(0.2, 0.32, 0.5), "painted_metal"))
	var wc := preload("res://scripts/world/digital_clock.gd").new()
	wc.position = Vector3(0,4.44,-D+.14)
	add_child(wc)
	wc.name = "WallClock"
	# Posters: Prop's idea of morale.
	Art.quad(self, Vector3(-W + 0.01, 2.0, 0.0), Vector2(0.6, 0.9), Art.surface("poster_employee"), Vector3(0, PI / 2, 0))
	Art.quad(self, Vector3(-2.4, 2.0, -D + 0.01), Vector2(0.6, 0.9), Art.surface("poster_safety"))
	# Fire extinguisher by the back wall.
	var red := Art.paint(Color(0.72, 0.1, 0.07), "painted_metal", 4.0)
	Art.cylinder(self, Vector3(-3.6, 0.75, -D + 0.18), 0.1, 0.55, red, 8)
	Art.box(self, Vector3(-3.6, 1.08, -D + 0.18), Vector3(0.06, 0.1, 0.06), Art.surface("plastic_dark"))
	Art.box(self, Vector3(-3.6, 1.5, -D + 0.01), Vector3(0.3, 0.3, 0.01), red)
	# A tyre stack and an oil drum for scale.
	var tyre := Art.surface("tyre")
	for i in 4:
		Art.cylinder(self, Vector3(8.4 + (i % 2) * 0.04, 0.11 + i * 0.22, -7.4), 0.33, 0.22, tyre, 12)
	var drum := Greybox.solid(self, Vector3(-9.2, 0.45, 7.3), Vector3(0.6, 0.9, 0.6), Color(0.2, 0.32, 0.5))
	for c in drum.get_children():
		if c is MeshInstance3D:
			c.visible = false
	var drum_paint := Art.paint(Color(0.2, 0.32, 0.5), "painted_metal", 3.0)
	Art.cylinder(drum, Vector3.ZERO, 0.3, 0.9, drum_paint, 12)
	for y in [-0.2, 0.2]:
		Art.cylinder(drum, Vector3(0, y, 0), 0.315, 0.04, drum_paint, 12)
	# A rolling tool chest against the right wall.
	_tool_chest(Vector3(W - 0.4, 0, -2.6))


## The blue radio. Its paint never dirties and always glows a little: once the growths have taken
## the bench it is the only thing left to find there.
func _radio(at: Vector3) -> void:
	var blue := Art.make("painted_metal", Color(0.05, 0.3, 0.95), {"scale": 6.0, "wear": 0.0, "rough": 0.45, "emit": Color(0.01, 0.12, 0.6), "emit_energy": 0.55})
	var trim := Greybox.mat(Color(0.78, 0.82, 0.86))
	var dark := Greybox.mat(Color(0.02, 0.04, 0.1))
	Art.box(self, at, Vector3(0.25, 0.22, 0.45), blue)
	Art.box(self, at + Vector3(0, 0.115, 0), Vector3(0.2, 0.015, 0.4), blue)
	for y in [-0.105, 0.1]:
		Art.box(self, at + Vector3(-0.122, y, 0), Vector3(0.012, 0.012, 0.45), trim)
	# Speaker cloth behind bars, the lit dial and two knobs.
	Art.box(self, at + Vector3(-0.126, -0.005, 0.1), Vector3(0.006, 0.16, 0.2), dark)
	for i in 6:
		Art.box(self, at + Vector3(-0.131, -0.07 + i * 0.026, 0.1), Vector3(0.008, 0.008, 0.2), blue)
	Art.box(self, at + Vector3(-0.128, 0.035, -0.11), Vector3(0.01, 0.08, 0.17), Greybox.mat(Color(0.55, 0.85, 1.0), 1.3, false))
	Art.box(self, at + Vector3(-0.135, 0.035, -0.09), Vector3(0.004, 0.08, 0.006), Greybox.mat(Color(0.8, 0.1, 0.05), 0.6, false))
	for z in [-0.16, -0.06]:
		Art.cylinder(self, at + Vector3(-0.135, -0.05, z), 0.025, 0.03, trim, 10, Vector3(0, 0, PI / 2))
	Art.cylinder(self, at + Vector3(0.05, 0.23, 0), 0.006, 0.35, Art.surface("steel"), 4, Vector3(0.5, 0, 0))  # aerial


## A workbench: wooden top over a steel frame with a lower shelf. Collision is the same box as before.
func _bench(center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = Greybox.LAYER_WORLD
	body.collision_mask = 0
	body.position = center
	add_child(body)
	Greybox.box_shape(body, Vector3.ZERO, size)
	var hy := size.y / 2
	Art.box(body, Vector3(0, hy - 0.03, 0), Vector3(size.x + 0.04, 0.06, size.z + 0.04), Art.surface("wood"))
	var frame := Art.paint(Color(0.3, 0.34, 0.3), "painted_metal", 3.0)
	var lx := size.x / 2 - 0.05
	var lz := size.z / 2 - 0.05
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			Art.box(body, Vector3(sx * lx, -0.03, sz * lz), Vector3(0.06, size.y - 0.06, 0.06), frame)
	Art.box(body, Vector3(0, -hy + 0.15, 0), Vector3(size.x - 0.06, 0.04, size.z - 0.06), Art.surface("wood"))
	Art.box(body, Vector3(0, hy - 0.1, 0), Vector3(size.x - 0.02, 0.08, size.z - 0.02), frame)


func _tool_chest(base: Vector3) -> void:
	var size := Vector3(0.6, 1.05, 1.1)
	var red := Art.paint(Color(0.62, 0.1, 0.08), "painted_metal", 3.0)
	var body := Art.solid(self, base + Vector3(0, size.y / 2 + 0.08, 0), size, red)
	var steel := Art.surface("steel")
	for i in 6:
		var y := -size.y / 2 + 0.12 + i * 0.16
		Art.box(body, Vector3(-size.x / 2 - 0.005, y + 0.06, 0), Vector3(0.01, 0.01, size.z - 0.1), Art.surface("plastic_dark"))
		Art.box(body, Vector3(-size.x / 2 - 0.02, y, 0), Vector3(0.02, 0.025, 0.4), steel)
	for sz in [-0.45, 0.45]:
		Art.cylinder(self, base + Vector3(0, 0.04, sz), 0.04, 0.04, Art.surface("rubber"), 8, Vector3(0, 0, PI / 2))
