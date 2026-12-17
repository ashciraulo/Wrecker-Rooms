class_name WreckArea
extends Node3D
## Base for the areas past the Back Lot (3 Wash Bay, 4 Undercroft, 5 Assembly). Each one is
## built far from the Workshop, as a child of it, and reached through an AreaDoor. Subclasses
## set the config vars in _init() (or _configure()), then build their geometry in _build(),
## creating at least `chute` (with add_hub()) and filling `bays`.
##
## What this base gives every area:
##   - its own WorldEnvironment, optional key light, post-process grade and ambience, swapped
##     in by Workshop.sync_areas() while the player is inside (see sync_player_area)
##   - bays of cars: spawn, an arrival animation (override _arrive), respawn after crushing
##   - area Gofers (one per level of gofer_upgrade), using the Gofer interface below
##   - its own Chute, quota board, time clock and catalogue (add_hub), so the player never
##     has to walk back to the Workshop to clock out or shop
##   - stats: <stat_prefix>_earned, <stat_prefix>_crushed, <stat_prefix>.<category>
##   - save/restore of its bays (plus anything _save_extra/_restore_extra add)
##
## Gofer interface (see Gofer): chute, gofer_drop_point(), is_inside_car_footprint(pos),
## owns_point(pos), gofer_route(from, dest).

signal player_entered
signal player_left
## A bay's car was crushed and the bay is empty (before any respawn).
signal car_cleared(bay: int)

## Set by subclasses.
var area_id: StringName = &"area"
var display_name := "Area"
var stat_prefix := "area"
var origin := Vector3.ZERO
## Half-extents (x, z) of the area's floor, in its own space, for owns_point().
var extent := Vector2(20, 20)
## Upgrade that opens the door to this area.
var key_id: StringName = &""
## Each bay: {"pos": Vector3, "yaw": float}. Cars face +X in car space. Bays may move (a
## conveyor): update bays[i].pos with the car, and footprint checks follow.
var bays: Array = []
## Car id -> weight.
var car_mix: Dictionary = {}
var car_colors: Array = [Color(0.5, 0.5, 0.5)]
var respawn_delay_base := 6.0
## False: crushed cars are not replaced automatically (the area spawns its own).
var auto_respawn := true
## Each level of this upgrade halves the respawn delay.
var respawn_upgrade: StringName = &""
var gofer_upgrade: StringName = &""
## Each level of this upgrade installs one WreckerArm, at bays in order.
var arm_upgrade: StringName = &""
## Where the player arrives through the door (area space) and which way they face.
var arrive_pos := Vector3.ZERO
var arrive_yaw := 0.0
## The doorway the hallway from the Workshop comes in by (area space): centre of the gap
## at floor level on the outer face of the area's wall, local -Z pointing OUT of the area.
## The area leaves a gap AreaDoor.DOORWAY_W x DOORWAY_H there, and keeps free, outside it,
## local x from -1.4 to turn * 11.4 and z from 0 to -(entrance_leg + 3.8), where turn is
## Workshop.DOOR_SLOTS[area_id].turn. Set has_entrance = false to build no hallway.
var entrance := Transform3D.IDENTITY
var entrance_leg := 4.0
var has_entrance := true
## The part of the world (XZ rectangle) that counts as this area. Default: 140 m around
## origin (areas are 300 m apart).
var bounds := Rect2()
## Prop event the first time the player walks in.
var arrive_event := ""
## Grade for the retro_post shader while inside (keys as in BackLot.GRADE). Empty: leave it.
var grade: Dictionary = {}

var workshop: Workshop
var cars: Array = []
var gofers: Array[Gofer] = []
var arms: Array[WreckerArm] = []
var chute: Chute
var board: WorkshopProps.QuotaBoard
var clock: WorkshopProps.TimeClock
var shop_terminal: WorkshopProps.ShopTerminal
var env: Environment
var key_light: DirectionalLight3D
var ambience: Node
var player_inside := false
var _rng := RandomNumberGenerator.new()


func _enter_tree() -> void:
	if bounds.size == Vector2.ZERO:
		bounds = Rect2(origin.x - 140.0, origin.z - 140.0, 280.0, 280.0)


func _ready() -> void:
	name = String(area_id).to_pascal_case()
	position = origin
	_rng.seed = hash(area_id)
	env = _make_environment()
	_build()
	cars.resize(bays.size())
	GameState.item_bought.connect(_on_item_bought)
	if chute:
		chute.part_consumed.connect(_on_part_consumed)


# --- For subclasses ------------------------------------------------------------------

## The area's sky, fog and ambient light. Override.
func _make_environment() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.05, 0.05, 0.05)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.6, 0.6)
	e.ambient_light_energy = 0.4
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	return e


## Builds the geometry. Override; call add_hub() somewhere in it.
func _build() -> void:
	pass


## How a new car turns up in its bay. Default: rises out of the floor.
func _arrive(car: Car, _bay: int) -> void:
	var y := car.position.y
	car.position.y = y - 1.6
	var tw := car.create_tween()
	tw.tween_property(car, "position:y", y, 2.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	Sfx.play_3d(&"car_rise", car.global_position, -6.0, 0.9, 0.05)


func _save_extra() -> Dictionary:
	return {}


func _restore_extra(_d: Dictionary) -> void:
	pass


## Called when the player walks in or out (after the env swap).
func _on_player_inside(_inside: bool) -> void:
	pass


## The Chute, a quota board, the time clock and a catalogue, in area space. The Chute
## faces `facing` (radians about Y); the board, clock and terminal are placed relative to it.
func add_hub(chute_pos: Vector3, facing: float) -> void:
	chute = Chute.new()
	chute.name = "Chute"
	add_child(chute)
	chute.position = chute_pos
	chute.rotation.y = facing
	var b := Basis(Vector3.UP, facing)
	board = WorkshopProps.QuotaBoard.new()
	board.name = "QuotaBoard"
	add_child(board)
	board.position = chute_pos + b * Vector3(2.9, 2.3, 0.1)
	board.rotation.y = facing
	clock = WorkshopProps.TimeClock.new()
	clock.name = "TimeClock"
	add_child(clock)
	clock.position = chute_pos + b * Vector3(-1.9, 1.45, 0.05)
	clock.rotation.y = facing
	clock.add_to_group(&"time_clock")
	shop_terminal = WorkshopProps.ShopTerminal.new()
	shop_terminal.name = "ShopTerminal"
	add_child(shop_terminal)
	shop_terminal.position = chute_pos + b * Vector3(-3.4, 0.9, 0.5)
	shop_terminal.rotation.y = facing
	Art.solid(self, chute_pos + b * Vector3(-3.4, 0.44, 0.45), Vector3(0.9, 0.88, 0.7) if absf(sin(facing)) < 0.5 else Vector3(0.7, 0.88, 0.9), Art.surface("steel_dark"))


# --- Area switching -------------------------------------------------------------------

## An area-space transform in world space (works before the area is in the tree).
func to_global_xf(xf: Transform3D) -> Transform3D:
	return Transform3D(Basis(), origin) * xf


func owns_point(pos: Vector3) -> bool:
	var l := to_local(pos)
	return absf(l.x) <= extent.x and absf(l.z) <= extent.y


## Swaps sky, light, grade and ambience to match where the player is. Workshop.sync_areas()
## calls the Back Lot's first (which resets everything to the Workshop's), then each area.
func sync_player_area() -> void:
	var p := workshop.player
	var inside := p != null and workshop.area_at(p.global_position) == area_id
	if inside:
		var we := workshop.world_environment()
		if we:
			we.environment = env
		var post := workshop.post_material()
		if post:
			for k in grade:
				post.set_shader_parameter(k, grade[k])
		var wa := workshop.get_node_or_null("Ambience") as WorkshopAmbience
		if wa and wa.room_tone:
			wa.room_tone.stream_paused = true
	if key_light:
		key_light.visible = inside
	if ambience and ambience.has_method(&"set_active"):
		ambience.set_active(inside)
	if inside != player_inside:
		player_inside = inside
		_on_player_inside(inside)
		if inside:
			player_entered.emit()
		else:
			player_left.emit()


# --- Cars -------------------------------------------------------------------------------

func spawn_car(bay: int, kind: StringName = &"", removed: Array = [], color: Variant = null, animate: bool = true) -> Car:
	if kind == &"":
		kind = pick_kind()
	var car := Car.new()
	car.name = "%sCar%d" % [name, bay]
	add_child(car)
	car.position = bays[bay].pos
	car.rotation.y = bays[bay].yaw
	car.build(workshop.car_def(kind), removed, color if color is Color else car_colors[_rng.randi() % car_colors.size()])
	car.crushed.connect(_on_car_crushed.bind(bay))
	cars[bay] = car
	_on_car_spawned(car, bay)
	if animate:
		_arrive(car, bay)
	return car


func _on_car_spawned(_car: Car, _bay: int) -> void:
	pass


func pick_kind() -> StringName:
	var r := _rng.randf()
	for k in car_mix:
		r -= car_mix[k]
		if r <= 0.0:
			return k
	return car_mix.keys()[0]


func respawn_delay() -> float:
	return respawn_delay_base / pow(2.0, GameState.level(respawn_upgrade)) if respawn_upgrade != &"" else respawn_delay_base


func _on_car_crushed(car: Car, bay: int) -> void:
	cars[bay] = null
	GameState.bump_stat(StringName(stat_prefix + "_earned"), car.def.shell_value)
	GameState.bump_stat(StringName(stat_prefix + "_crushed"))
	car_cleared.emit(bay)
	if auto_respawn and is_inside_tree():
		get_tree().create_timer(respawn_delay()).timeout.connect(func():
			if cars[bay] == null:
				spawn_car(bay))


func _on_part_consumed(part: Part, value: int) -> void:
	GameState.bump_stat(StringName(stat_prefix + "_earned"), value)
	if part.def.category != &"":
		GameState.bump_stat(StringName(stat_prefix + "." + part.def.category))


## Car footprint half-size in car space (x along the car, z across).
const FOOTPRINT := Vector2(2.75, 1.1)


func _car_local(i: int, pos: Vector3) -> Vector3:
	var b: Dictionary = bays[i]
	return Basis(Vector3.UP, b.yaw).inverse() * (to_local(pos) - b.pos)


func is_inside_car_footprint(pos: Vector3) -> bool:
	for i in bays.size():
		if cars[i] == null:
			continue
		var l := _car_local(i, pos)
		if absf(l.x) < FOOTPRINT.x and absf(l.z) < FOOTPRINT.y:
			return true
	return false


## Returns pos moved out beside the car if it is inside a car's footprint, else pos.
func clear_of_cars(pos: Vector3) -> Vector3:
	for i in bays.size():
		var car = cars[i]
		if car == null or not is_instance_valid(car) or car.is_crushed:
			continue
		var l := _car_local(i, pos)
		if absf(l.x) < FOOTPRINT.x - 0.4 and absf(l.z) < FOOTPRINT.y - 0.05:
			var local: Vector3 = car.to_local(pos)
			var side := signf(local.z) if absf(local.z) > 0.01 else 1.0
			local.z = side * (Part.POP_SIDE_DISTANCE + 0.1)
			var out: Vector3 = car.to_global(local)
			out.y = pos.y
			return out
	return pos


# --- Gofers -------------------------------------------------------------------------------

func gofer_home(i: int) -> Vector3:
	return chute.position + chute.basis * Vector3(-1.5 + i * 0.9, 0, 3.2)


func sync_gofers() -> void:
	if gofer_upgrade == &"":
		return
	while gofers.size() < GameState.level(gofer_upgrade):
		var g := Gofer.new()
		g.name = "%sGofer%d" % [name, gofers.size()]
		g.workshop = self
		add_child(g)
		g.home = to_global(gofer_home(gofers.size()))
		g.global_position = g.home
		g.rotation.y = chute.rotation.y
		gofers.append(g)


func gofer_drop_point() -> Vector3:
	return chute.global_position + chute.global_basis * Vector3(0, 0, 1.75)


## Default routing: straight there. Areas with rows of cars override this.
func gofer_route(_from: Vector3, dest: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = [dest * Vector3(1, 0, 1)]
	return out


func _on_item_bought(id: StringName) -> void:
	if id == gofer_upgrade:
		sync_gofers()
	elif id == arm_upgrade:
		sync_arms()


# --- Wrecker arms ------------------------------------------------------------------------

## Where bay i's arm stands, in area space: in front of the car's nose. Override for layouts
## where that blocks an aisle.
func arm_mount(i: int) -> Transform3D:
	var b: Dictionary = bays[i]
	var basis := Basis(Vector3.UP, b.yaw)
	return Transform3D(basis.rotated(Vector3.UP, -PI / 2), b.pos + basis * Vector3(3.3, 0, 0.0))


func sync_arms() -> void:
	if arm_upgrade == &"":
		return
	while arms.size() < mini(GameState.level(arm_upgrade), bays.size()):
		var arm := WreckerArm.new()
		arm.name = "%sArm%d" % [name, arms.size()]
		arm.area = self
		arm.bay = arms.size()
		add_child(arm)
		arm.transform = arm_mount(arm.bay)
		arms.append(arm)


# --- Save / load ---------------------------------------------------------------------------

func get_save_state() -> Dictionary:
	var saved := []
	for c in cars:
		saved.append(c.save_state() if c != null and is_instance_valid(c) and not c.is_crushed else null)
	var d := {"bays": saved}
	d.merge(_save_extra())
	return d


func restore(d: Dictionary) -> void:
	var saved: Array = d.get("bays", [])
	for i in bays.size():
		var b = saved[i] if i < saved.size() else null
		if b == null:
			spawn_car(i, &"", [], null, false)
		else:
			spawn_car(i, StringName(b.get("car", car_mix.keys()[0])), b.get("removed", []), Color.html(b.get("color", "6b737f")), false)
	sync_gofers()
	sync_arms()
	_restore_extra(d)


## The area's lights, for the blackout and ambience: any Light3D under this node in the
## group &"area_lights".
func area_lights() -> Array[Light3D]:
	var out: Array[Light3D] = []
	for l in get_tree().get_nodes_in_group(&"area_lights"):
		if l is Light3D and is_ancestor_of(l):
			out.append(l)
	return out
