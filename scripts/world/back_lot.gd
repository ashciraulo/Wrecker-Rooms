class_name BackLot
extends Node3D
## Area 2: the Back Lot. An outdoor scrapyard under a flat white sky with no sun, reached
## through a door behind the Workshop's parts shelf once the Back Lot key is bought.
##
## It is built far from the Workshop (at ORIGIN) and the doors move the player between the
## two, swapping the sky and ambience. Layout, in this node's space (+Z is south):
##   - the hub: the yard Chute, the quota board and the tower crane's mast, at the middle
##   - eight bays in two rows (north and south of the hub); the crane drops cars into them
##   - the site office (east), with the door back to the Workshop and a catalogue terminal
##   - a wall of shipping containers along the north edge, with one container missing: the
##     gap opens onto the fence lane, which loops (walk along it far enough and you are
##     back at the same gap, see _update_loop)
##   - shelters (roofed spots) for the yard's siren rule, in group &"shelters"
## Distances are metres. The workshop owns saving; this node saves its bays.

signal player_entered
signal player_left

const ORIGIN := Vector3(-300, 0, 0)
const YARD := Vector2(24.0, 18.0)  # half-extents of the fenced yard
const BAYS := [Vector3(-13.5, 0, -10), Vector3(-4.5, 0, -10), Vector3(4.5, 0, -10), Vector3(13.5, 0, -10),
	Vector3(-13.5, 0, 10), Vector3(-4.5, 0, 10), Vector3(4.5, 0, 10), Vector3(13.5, 0, 10)]
const AISLE_NORTH := -6.0
const AISLE_SOUTH := 6.0
const HUB_HALF_X := 5.5
## Cars that turn up in the yard, with weights.
const CAR_MIX := {&"saloon": 0.62, &"ute": 0.38}
const CAR_COLORS := [Color(0.42, 0.45, 0.5), Color(0.7, 0.66, 0.55), Color(0.5, 0.18, 0.15), Color(0.2, 0.3, 0.42),
	Color(0.32, 0.38, 0.3), Color(0.75, 0.74, 0.7), Color(0.25, 0.25, 0.27), Color(0.55, 0.45, 0.25)]
const RESPAWN_DELAY := 8.0
const CRANE_POS := Vector3(0, 0, -3.6)
const CRANE_HEIGHT := 16.0
const JIB_LENGTH := 20.0
const DROP_TIME := 3.2

## The north boundary: a row of containers, two high, with the gap to the fence lane.
const CONTAINER_LEN := 6.0
const CONTAINER_W := 2.44
const CONTAINER_H := 2.6
const WALL_Z := -19.4
const GATE_X := -6.0
const LANE_Z := -22.6  # middle of the fence lane
const LANE_OUTER_Z := -24.6
## The lane's pattern repeats every PERIOD metres; walking more than LOOP_REACH from the
## gate moves you by LOOP_SHIFT (a whole number of periods), back towards the same gate.
const PERIOD := 18.0
const LOOP_SHIFT := 108.0
const LOOP_REACH := 54.0
const LANE_EXTENT := 112.0

## Where the player arrives, and the doors.
const ARRIVE_POS := Vector3(22.6, 0.1, 0.0)
const OFFICE := Rect2(18.6, -3.4, 5.4, 6.8)  # x, z, size
const WORKSHOP_DOOR := Vector3(-9.97, 0, -4.0)  # in the Workshop, behind the parts shelf
const WORKSHOP_ARRIVE := Vector3(-8.9, 0.05, -4.0)
const SHELF_OPEN := Vector3(0, 0, 3.6)
const SHELF_SLIDE_TIME := 3.0
const SHELF_CENTRE := Vector3(-9.6, 1.5, -4.0)  # Workshop space
const SHELF_SEE_RANGE := 22.0  # anywhere in the Workshop with a clear view
const SHELF_SEE_DOT := 0.85  # about 32 degrees either side of straight ahead
const SHELF_KNOCK_EVERY := 6.0

var workshop: Workshop
var chute: Chute
var cars: Array = [null, null, null, null, null, null, null, null]
var gofers: Array[Gofer] = []
var shelters: Array[Area3D] = []
var env: Environment
var sun: DirectionalLight3D
var ambience: Node3D
var shop_terminal: WorkshopProps.ShopTerminal
var jib: Node3D
var hook: Node3D
var player_inside := false
var loops := 0
## Set while the siren rule has the crane (its magnet sweep): new cars wait their turn.
var crane_locked := false:
	set(v):
		crane_locked = v
		if not v and not _dropping:
			_next_drop()
var _workshop_env: Environment
var _workshop_grade: Dictionary = {}
var _drop_queue: Array[int] = []
var _dropping := false
var _fade: ColorRect
var _mats: Dictionary = {}
var _rng := RandomNumberGenerator.new()
## True while the shelf is waiting for the catalogue to close, or sliding.
var shelf_moving := false
## True once the key is bought and the catalogue closed, until the player looks at the shelf.
var shelf_waiting := false
var _knock_timer := 0.0
var _door_lamp: OmniLight3D
var _door_bulb: MeshInstance3D


func _ready() -> void:
	name = "BackLot"
	position = ORIGIN
	_rng.seed = 4410
	_build_environment()
	_build_ground_and_fences()
	_build_container_wall_and_lane()
	_build_hub()
	_build_office()
	_build_shelters()
	_build_floodlights()
	_build_decor()
	AuditorClue.place(self, "back_lot", "The fence doesn't end. Don't waste your legs on it. The way out was never outside. It's the clock. R.",
		Vector3(GATE_X + 9.0, 1.3, WALL_Z - CONTAINER_W / 2 - 0.01), PI)
	_build_fade()
	ambience = BackLotAmbience.new()
	ambience.name = "Ambience"
	add_child(ambience)
	ambience.set_active(false)
	GameState.item_bought.connect(_on_item_bought)
	chute.part_consumed.connect(_on_part_consumed)


func _physics_process(delta: float) -> void:
	if shelf_waiting:
		_update_shelf_wait(delta)
	if player_inside:
		_update_loop()


# --- Area switching ---------------------------------------------------------------------

func owns_point(pos: Vector3) -> bool:
	var l := to_local(pos)
	return absf(l.x) <= YARD.x and absf(l.z) <= YARD.y


## True if a world position is in the Back Lot at all (yard, lane, office), not the Workshop.
static func is_back_lot_point(pos: Vector3) -> bool:
	return Workshop.area_id_at(pos) == &"back_lot"


## Moves the player between the Workshop and the yard, with a short fade.
func travel(to_yard: bool) -> void:
	var player := workshop.player
	if player == null or _fade.visible:
		return
	player.input_enabled = false
	Sfx.play_3d(&"door_rattle", player.global_position, -6.0, 0.9)
	_fade.visible = true
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.35)
	tw.tween_callback(func():
		if to_yard:
			player.global_position = to_global(ARRIVE_POS)
			player.rotation.y = PI / 2
		else:
			player.global_position = workshop.to_global(WORKSHOP_ARRIVE)
			player.rotation.y = -PI / 2
		player.velocity = Vector3.ZERO
		workshop.sync_areas()
		Sfx.play_3d(&"door_rattle", player.global_position, -8.0, 0.8))
	tw.tween_interval(0.25)
	tw.tween_property(_fade, "color:a", 0.0, 0.45)
	tw.tween_callback(func():
		_fade.visible = false
		player.input_enabled = true
		if to_yard:
			Prop.event("enter_back_lot"))


## Matches the sky, light and ambience to where the player is (after travel or loading).
func sync_player_area() -> void:
	var inside := workshop.player != null and is_back_lot_point(workshop.player.global_position)
	var we := _world_environment()
	if we:
		if _workshop_env == null:
			_workshop_env = we.environment
		we.environment = env if inside else _workshop_env
	sun.visible = inside
	_apply_grade(inside)
	ambience.set_active(inside)
	# The Workshop's room tone is the only one of its sounds that isn't positional.
	var wa := workshop.get_node_or_null("Ambience") as WorkshopAmbience
	if wa and wa.room_tone:
		wa.room_tone.stream_paused = inside
	if inside != player_inside:
		player_inside = inside
		if inside:
			player_entered.emit()
		else:
			player_left.emit()


## The post-process grade: the plan's flat grey-white for the yard, the Workshop's own
## warm grade when back inside.
const GRADE := {"shadow_tone": Vector3(0.95, 0.98, 1.0), "highlight_tone": Vector3(1.0, 1.0, 0.97),
	"saturation": 0.72, "contrast": 1.04}


func _apply_grade(inside: bool) -> void:
	var post := _post_material()
	if post == null:
		return
	if _workshop_grade.is_empty():
		for k in GRADE:
			_workshop_grade[k] = post.get_shader_parameter(k)
	var g: Dictionary = GRADE if inside else _workshop_grade
	for k in g:
		if g[k] != null:
			post.set_shader_parameter(k, g[k])


func _post_material() -> ShaderMaterial:
	for c in workshop.get_children():
		if c is CanvasLayer:
			for r in c.get_children():
				if r is ColorRect and r.material is ShaderMaterial and String(r.material.shader.resource_path).ends_with("retro_post.gdshader"):
					return r.material
	return null


func _world_environment() -> WorldEnvironment:
	for c in workshop.get_children():
		if c is WorldEnvironment:
			return c
	return null


## The fence lane loops: far enough from the gap in the containers, the player is moved a
## whole number of pattern periods back towards it. Everything in sight is identical at both
## spots (the fog hides anything further), so the gap just appears ahead again.
func _update_loop() -> void:
	var player := workshop.player
	var l := to_local(player.global_position)
	if l.z > WALL_Z - CONTAINER_W / 2 or l.z < LANE_OUTER_Z - 0.5:
		return
	var off := l.x - GATE_X
	if absf(off) <= LOOP_REACH:
		return
	var shift := -signf(off) * LOOP_SHIFT
	player.global_position += global_basis * Vector3(shift, 0, 0)
	loops += 1
	GameState.bump_stat(&"fence_loops")
	if loops == 1:
		Prop.event("fence_loop")
	elif loops == 3:
		Prop.event("fence_loop_again")


# --- Cars --------------------------------------------------------------------------------

func spawn_car(bay: int, kind: StringName = &"", removed: Array = [], color: Variant = null, drop: bool = true) -> Car:
	if kind == &"":
		kind = _pick_kind()
	var car := Car.new()
	car.name = "YardCar%d" % bay
	add_child(car)
	var b: Vector3 = BAYS[bay]
	car.position = b
	car.rotation.y = PI / 2 if b.z < 0 else -PI / 2
	car.build(workshop.car_def(kind), removed, color if color is Color else CAR_COLORS[_rng.randi() % CAR_COLORS.size()])
	car.crushed.connect(_on_car_crushed.bind(bay))
	cars[bay] = car
	if drop:
		_drop(car, bay)
	return car


func _pick_kind() -> StringName:
	var r := _rng.randf()
	for k in CAR_MIX:
		r -= CAR_MIX[k]
		if r <= 0.0:
			return k
	return CAR_MIX.keys()[0]


## The crane swings round, and the car comes down out of the sky on its cable. One at a
## time: later drops wait their turn, hidden up in the fog.
func _drop(car: Car, bay: int) -> void:
	car.position.y = CRANE_HEIGHT - 2.0
	car.visible = false
	if _dropping or crane_locked:
		if not bay in _drop_queue:
			_drop_queue.append(bay)
		return
	_dropping = true
	var b: Vector3 = BAYS[bay]
	var to := b - CRANE_POS
	var yaw := atan2(-to.z, to.x)
	var radius := Vector2(to.x, to.z).length()
	var cable := Art.cylinder(car, Vector3(0, 0, 0), 0.03, 1.0, _mat("cable"), 4)
	cable.name = "Cable"
	var tw := create_tween()
	tw.tween_property(jib, "rotation:y", yaw, 1.4).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(hook, "position:x", radius, 1.4).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func():
		car.visible = true
		Sfx.play_3d(&"building_creak", to_global(b + Vector3.UP * 6.0), -4.0, 0.7))
	tw.tween_method(_lower.bind(car, cable), CRANE_HEIGHT - 2.0, 0.0, DROP_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(_landed.bind(car, cable, b))


func _lower(y: float, car: Car, cable: Node3D) -> void:
	car.position.y = y
	# The cable runs from the car's roof up to the trolley.
	var top := CRANE_HEIGHT - 2.0 - y + 0.2
	cable.position.y = 1.5 + top / 2
	cable.scale.y = maxf(top, 0.01)


func _landed(car: Car, cable: Node3D, b: Vector3) -> void:
	cable.queue_free()
	car.position.y = 0.0
	Sfx.play_3d(&"landing", to_global(b), 0.0, 0.6)
	Sfx.play_3d(&"thump", to_global(b), -2.0, 0.5)
	if player_inside:
		workshop.player.add_shake(0.25)
		Prop.event("first_yard_car")
	_dropping = false
	_next_drop()


func is_dropping() -> bool:
	return _dropping


func _next_drop() -> void:
	if crane_locked:
		return
	while not _drop_queue.is_empty():
		var next: int = _drop_queue.pop_front()
		var c: Car = cars[next]
		if c != null and is_instance_valid(c) and not c.visible:
			_drop(c, next)
			return


func respawn_delay() -> float:
	return RESPAWN_DELAY / pow(2.0, GameState.level(&"yard_crane"))


func _on_car_crushed(car: Car, bay: int) -> void:
	cars[bay] = null
	GameState.bump_stat(&"yard_earned", car.def.shell_value)
	GameState.bump_stat(&"yard_crushed")
	if is_inside_tree():
		get_tree().create_timer(respawn_delay()).timeout.connect(func():
			if cars[bay] == null:
				spawn_car(bay))


func _on_part_consumed(part: Part, value: int) -> void:
	GameState.bump_stat(&"yard_earned", value)
	if part.def.category != &"":
		GameState.bump_stat(StringName("yard." + part.def.category))
		if part.def.category == &"cats":
			Prop.event("first_cat")


func is_inside_car_footprint(pos: Vector3) -> bool:
	var l := to_local(pos)
	for i in BAYS.size():
		if cars[i] == null:
			continue
		var b: Vector3 = BAYS[i]
		if absf(l.x - b.x) < 1.15 and absf(l.z - b.z) < 2.95:
			return true
	return false


# --- Gofers ------------------------------------------------------------------------------

func sync_gofers() -> void:
	while gofers.size() < GameState.level(&"yard_gofer"):
		var g := Gofer.new()
		g.name = "YardGofer%d" % gofers.size()
		g.workshop = self
		add_child(g)
		g.home = to_global(Vector3(-3.6 + gofers.size() * 0.9, 0, 5.0))
		g.global_position = g.home
		g.rotation.y = PI
		gofers.append(g)


func gofer_drop_point() -> Vector3:
	return chute.global_position + chute.global_basis * Vector3(0, 0, 1.75)


## Yard routing: out of a bay row to its aisle, round the end of the hub if crossing from
## one side to the other, then into the destination's row.
func gofer_route(from: Vector3, dest: Vector3) -> Array[Vector3]:
	var a := to_local(from)
	var d := to_local(dest)
	var pts: Array[Vector3] = []
	var a_north := a.z < -5.0
	var d_north := d.z < -5.0
	var a_aisle := AISLE_NORTH if a_north else AISLE_SOUTH
	var d_aisle := AISLE_NORTH if d_north else AISLE_SOUTH
	if absf(a.z) > 7.0 and absf(a.x - d.x) > 0.5:
		pts.append(Vector3(a.x, 0, a_aisle))
	if a_north != d_north:
		var sx := signf(a.x) if absf(a.x) > 0.5 else (signf(d.x) if absf(d.x) > 0.5 else 1.0)
		var x := sx * (HUB_HALF_X + 0.5)
		if pts.is_empty() and absf(a.x) < HUB_HALF_X:
			pts.append(Vector3(a.x, 0, a_aisle))
		pts.append(Vector3(x, 0, a_aisle))
		pts.append(Vector3(x, 0, d_aisle))
	if absf(d.z) > 7.0 and absf(a.x - d.x) > 0.5:
		pts.append(Vector3(d.x, 0, d_aisle))
	pts.append(Vector3(d.x, 0, d.z))
	var out: Array[Vector3] = []
	for p in pts:
		out.append(to_global(p) * Vector3(1, 0, 1))
	return out


# --- Unlocking ---------------------------------------------------------------------------

func _on_item_bought(id: StringName) -> void:
	if id == &"back_lot_key":
		open_shelf(true)
	elif id == &"yard_gofer":
		sync_gofers()


## Slides the Workshop's parts shelf aside to show the door. When animated, the shelf waits
## until the catalogue is closed and the player is actually looking at it; until then
## something knocks behind it every few seconds to draw them over. Then: a creak, a long
## scrape, a little shake, and the lamp over the door flickers on.
func open_shelf(animate: bool) -> void:
	var shelf := workshop.get_node_or_null("PartsShelf") as Node3D
	if shelf == null:
		return
	if not animate:
		shelf.position = SHELF_OPEN
		set_door_lamp(true)
		return
	shelf_moving = true
	var hud := workshop.hud
	if hud != null and hud.shop != null and hud.shop.visible:
		await hud.shop_closed
	if not is_instance_valid(shelf):
		return
	_knock_timer = 1.2  # first knock soon after the catalogue closes
	shelf_waiting = true


## True when the player is in the Workshop, near enough, facing the shelf and can see it.
func player_sees_shelf() -> bool:
	var p := workshop.player
	if p == null or not is_instance_valid(p) or not p.input_enabled or player_inside:
		return false
	if Workshop.area_id_at(p.global_position) != &"workshop":
		return false
	var cam: Camera3D = p.camera
	var target := workshop.to_global(SHELF_CENTRE)
	var to := target - cam.global_position
	if to.length() > SHELF_SEE_RANGE:
		return false
	if (-cam.global_basis.z).dot(to.normalized()) < SHELF_SEE_DOT:
		return false
	# Ray runs a little past the centre so it meets the shelf's back sheet between the boards.
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, target + to.normalized() * 1.0, Greybox.LAYER_WORLD, [p.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var shelf := workshop.get_node_or_null("PartsShelf")
	return not hit.is_empty() and shelf != null and shelf.is_ancestor_of(hit.collider)


func _update_shelf_wait(delta: float) -> void:
	if player_sees_shelf():
		shelf_waiting = false
		_slide_shelf()
		return
	_knock_timer -= delta
	if _knock_timer <= 0.0:
		_knock_timer = SHELF_KNOCK_EVERY
		var at := workshop.to_global(WORKSHOP_DOOR + Vector3(0.3, 1.3, 0))
		var tw := create_tween()
		for i in 3:
			tw.tween_callback(func(): Sfx.play_3d(&"clunk", at, 2.0, 0.6 + 0.04 * i))
			tw.tween_interval(0.28)


func _slide_shelf() -> void:
	var shelf := workshop.get_node_or_null("PartsShelf") as Node3D
	if shelf == null:
		return
	var at := workshop.to_global(WORKSHOP_DOOR + Vector3(0.6, 1.2, 0))
	var tw := shelf.create_tween()
	tw.tween_interval(0.3)
	tw.tween_callback(func(): Sfx.play_3d(&"building_creak", at, 0.0, 0.7))
	tw.tween_interval(0.4)
	tw.tween_callback(func(): _shake(0.15))
	tw.tween_property(shelf, "position", SHELF_OPEN, SHELF_SLIDE_TIME).set_trans(Tween.TRANS_SINE)
	for i in 3:
		tw.parallel().tween_callback(func(): Sfx.play_3d(&"building_creak", at + Vector3(0, 0, 1.2 * i), -3.0, 0.55 + 0.05 * i)).set_delay(0.9 * i)
		tw.parallel().tween_callback(func(): _shake(0.08)).set_delay(0.9 * i + 0.3)
	tw.tween_callback(func():
		Sfx.play_3d(&"clunk", workshop.to_global(WORKSHOP_DOOR + Vector3(0.5, 0.5, 2.0)), 0.0, 0.7)
		_shake(0.2))
	tw.tween_interval(0.5)
	tw.tween_callback(_flicker_lamp_on)


func _shake(amount: float) -> void:
	var p := workshop.player
	if p != null and is_instance_valid(p) and not player_inside:
		p.add_shake(amount)


func _flicker_lamp_on() -> void:
	var tw := create_tween()
	for on in [true, false, true, false, false, true]:
		tw.tween_callback(set_door_lamp.bind(on))
		tw.tween_interval(0.09)
	tw.tween_callback(func(): shelf_moving = false)


## The caged lamp over the Back Lot door: dark until the key is bought.
func set_door_lamp(on: bool) -> void:
	if _door_lamp == null:
		return
	_door_lamp.visible = on
	_door_bulb.material_override = Greybox.mat(Color(1.0, 0.85, 0.55), 2.5, false) if on else Greybox.mat(Color(0.3, 0.28, 0.25), 0.0, false)


## Builds the door behind the shelf, in the Workshop. Called by the Workshop after its props.
func build_workshop_door() -> void:
	var door := TransitDoor.new()
	door.name = "BackLotDoor"
	door.back_lot = self
	door.to_yard = true
	workshop.add_child(door)
	door.position = WORKSHOP_DOOR
	door.rotation.y = PI / 2
	# Lamp above the door, on the wall above the shelf. Kept under its own node so the
	# Workshop's horror doesn't take it for a ceiling fixture.
	var rig := Node3D.new()
	rig.name = "BackLotDoorLamp"
	workshop.add_child(rig)
	rig.position = WORKSHOP_DOOR
	Art.box(rig, Vector3(0.08, 3.25, 0), Vector3(0.16, 0.06, 0.2), Art.surface("steel_dark"))
	_door_bulb = Art.cylinder(rig, Vector3(0.18, 3.17, 0), 0.06, 0.12, Greybox.mat(Color(0.3, 0.28, 0.25), 0.0, false), 8)
	_door_lamp = OmniLight3D.new()
	_door_lamp.name = "Light"
	_door_lamp.light_color = Color(1.0, 0.8, 0.5)
	_door_lamp.light_energy = 1.6
	_door_lamp.omni_range = 4.5
	_door_lamp.position = Vector3(0.4, 3.0, 0)
	rig.add_child(_door_lamp)
	set_door_lamp(GameState.owns(&"back_lot_key"))


# --- Save / load -------------------------------------------------------------------------

func get_save_state() -> Dictionary:
	var bays := []
	for c in cars:
		bays.append(c.save_state() if c != null and is_instance_valid(c) and not c.is_crushed else null)
	return {"bays": bays, "loops": loops}


func restore(d: Dictionary) -> void:
	var bays: Array = d.get("bays", [])
	for i in BAYS.size():
		var b = bays[i] if i < bays.size() else null
		if b == null:
			spawn_car(i, &"", [], null, false)
		else:
			spawn_car(i, StringName(b.get("car", "saloon")), b.get("removed", []), Color.html(b.get("color", "6b737f")), false)
	loops = int(d.get("loops", 0))
	if GameState.owns(&"back_lot_key"):
		open_shelf(false)
	sync_gofers()
	sync_player_area()


# --- Building: sky, ground, fences -----------------------------------------------------

func _mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m: Material
	match key:
		"gravel": m = Art.make("gravel", Color(0.96, 0.95, 0.92), {"scale": 0.25, "world": true, "rough": 1.0, "spec": 0.05})
		"lane": m = Art.make("gravel", Color(0.86, 0.86, 0.84), {"scale": 0.25, "world": true, "rough": 1.0, "spec": 0.05})
		"chainlink":
			m = Art.make("chainlink", Color.WHITE, {"uv": true, "cut": 0.5, "metal": 0.3})
			m.set_shader_parameter("uv_scale", Vector2(6.0, 4.0))
		"corrugated": m = Art.make("corrugated", Color(0.72, 0.74, 0.72), {"scale": 1.0, "mask": true, "metal": 0.3})
		"office": m = Art.paint(Color(0.82, 0.8, 0.7), "painted_metal", 1.5)
		"cable": m = Art.surface("steel_dark")
		"crane": m = Art.paint(Color(0.86, 0.66, 0.12), "painted_metal", 2.0)
		"sign": m = Art.make("yard_sign", Color.WHITE, {"uv": true})
		"post": m = Art.paint(Color(0.5, 0.52, 0.5), "painted_metal", 3.0)
		_:
			if key.begins_with("container:"):
				m = Art.make("container", Color.html(key.substr(10)), {"scale": 0.5, "mask": true, "metal": 0.2})
			elif key.begins_with("wreck:"):
				m = Art.paint(Color.html(key.substr(6)), "car_paint", 1.5)
	_mats[key] = m
	return m


func _build_environment() -> void:
	# Flat white sky, no sun, fog that swallows everything past forty-odd metres.
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.83, 0.84, 0.83)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.86, 0.87, 0.86)
	env.ambient_light_energy = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.83, 0.84, 0.83)
	env.fog_light_energy = 1.0
	env.fog_density = 1.0
	env.fog_depth_begin = 4.0
	env.fog_depth_end = 44.0
	env.fog_depth_curve = 0.8
	env.fog_sky_affect = 1.0
	# A weak, shadowless light from straight overhead, just enough to model shapes.
	sun = DirectionalLight3D.new()
	sun.name = "FlatLight"
	sun.light_color = Color(0.95, 0.96, 0.98)
	sun.light_energy = 0.45
	sun.shadow_enabled = false
	sun.rotation = Vector3(deg_to_rad(-75), deg_to_rad(20), 0)
	sun.visible = false
	add_child(sun)


func _build_ground_and_fences() -> void:
	# One big gravel slab for the yard and everything round it.
	Art.solid(self, Vector3(-5, -0.1, -10), Vector3(2.0 * LANE_EXTENT + 30.0, 0.2, 110), _mat("gravel"))
	# Puddles and oil in the yard.
	var stain := Art.surface("oil_stain")
	for i in 14:
		var p := Vector3(_rng.randf_range(-20, 20), 0.006 + i * 0.0005, _rng.randf_range(-15, 15))
		var s := _rng.randf_range(0.8, 2.2)
		Art.floor_decal(self, p, Vector2(s, s * 0.7), stain, _rng.randf() * TAU)
	# Painted bay outlines.
	var line := Art.surface("yellow_line")
	for b in BAYS:
		for sx in [-1.6, 1.6]:
			Art.box(self, b + Vector3(sx, 0.005, 0), Vector3(0.1, 0.01, 6.0), line)
	# Chain-link round the east, west and south sides (the north side is the container wall).
	_fence_run(Vector3(-YARD.x, 0, -YARD.y), Vector3(-YARD.x, 0, YARD.y))
	_fence_run(Vector3(-YARD.x, 0, YARD.y), Vector3(YARD.x, 0, YARD.y))
	_fence_run(Vector3(YARD.x, 0, YARD.y), Vector3(YARD.x, 0, OFFICE.position.y + OFFICE.size.y))
	_fence_run(Vector3(YARD.x, 0, OFFICE.position.y), Vector3(YARD.x, 0, -YARD.y))


## A straight chain-link fence between two floor points, in 3 m panels with posts.
func _fence_run(a: Vector3, b: Vector3, solid := true) -> void:
	var dir := b - a
	var length := dir.length()
	var n := maxi(int(round(length / 3.0)), 1)
	var step := dir / n
	var yaw := atan2(-dir.z, dir.x)
	var h := 2.4
	for i in n:
		var c := a + step * (i + 0.5)
		for flip in [0.0, PI]:
			Art.quad(self, c + Vector3(0, h / 2, 0), Vector2(step.length(), h), _mat("chainlink"), Vector3(0, yaw + flip, 0))
		_post(a + step * i, h + 0.1)
		# Top rail.
		var rail := Art.cylinder(self, c + Vector3(0, h, 0), 0.025, step.length(), _mat("post"), 5, Vector3(0, yaw, PI / 2))
		rail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_post(b, h + 0.1)
	if solid:
		var body := StaticBody3D.new()
		body.collision_layer = Greybox.LAYER_WORLD
		body.collision_mask = 0
		body.position = (a + b) / 2 + Vector3(0, h / 2, 0)
		body.rotation.y = yaw
		add_child(body)
		Greybox.box_shape(body, Vector3.ZERO, Vector3(length, h, 0.1))


func _post(p: Vector3, h: float) -> void:
	Art.cylinder(self, p + Vector3(0, h / 2, 0), 0.04, h, _mat("post"), 6)


# --- Building: the container wall and the fence lane -----------------------------------

func _build_container_wall_and_lane() -> void:
	var colors := ["8a3a26", "2f5a6e", "6e6a2a"]
	# Containers sit at GATE_X + 3 + 6k; the one at k = -1 is missing (the gap).
	var start_k := int(floor((-LANE_EXTENT - GATE_X) / CONTAINER_LEN))
	var end_k := int(ceil((LANE_EXTENT - GATE_X) / CONTAINER_LEN))
	for i in range(start_k, end_k):
		if i == -1:
			continue
		var x := GATE_X + CONTAINER_LEN / 2 + i * CONTAINER_LEN
		var c: String = colors[posmod(i, 3)]
		for level in 2:
			# The top row runs one colour step behind, so the pattern still repeats every 18 m.
			var col: String = c if level == 0 else colors[posmod(i + 1, 3)]
			_container(Vector3(x, level * CONTAINER_H, WALL_Z), col)
	# Gate posts at the gap and a sign on the container beside it.
	for gx in [GATE_X - CONTAINER_LEN / 2, GATE_X + CONTAINER_LEN / 2]:
		_post(Vector3(gx, 0, WALL_Z + CONTAINER_W / 2 + 0.1), 2.6)
	# The lane: a strip of darker gravel, and the outer chain-link fence.
	Art.box(self, Vector3(0, 0.004, LANE_Z), Vector3(2.0 * LANE_EXTENT, 0.01, 4.2), _mat("lane"))
	_fence_run(Vector3(-LANE_EXTENT, 0, LANE_OUTER_Z), Vector3(LANE_EXTENT, 0, LANE_OUTER_Z))
	# Lane ends (never seen: the loop turns you round long before).
	for ex in [-LANE_EXTENT, LANE_EXTENT]:
		Art.solid(self, Vector3(ex, 1.5, (WALL_Z + LANE_OUTER_Z) / 2), Vector3(0.3, 3.0, 6.0), _mat("post"))
	# Beyond the outer fence: rows of stacked wrecks receding into the fog, same pattern
	# every PERIOD metres so the loop can't be spotted.
	for i in range(int(-LANE_EXTENT / PERIOD) - 1, int(LANE_EXTENT / PERIOD) + 1):
		var base := i * PERIOD + GATE_X
		for row in [[-28.0, 0.0, 3], [-33.5, 6.0, 2], [-39.0, 2.5, 4], [-28.0, 9.0, 2], [-33.5, 14.5, 3]]:
			_wreck_stack(Vector3(base + row[1], 0, row[0]), row[2], posmod(int(row[1]), 5))


func _container(base: Vector3, color: String) -> void:
	var body := Art.solid(self, base + Vector3(0, CONTAINER_H / 2, 0), Vector3(CONTAINER_LEN - 0.04, CONTAINER_H, CONTAINER_W), _mat("container:" + color))
	# Corner castings and door bars on the short ends.
	var dark := Art.surface("steel_dark")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			Art.box(body, Vector3(sx * (CONTAINER_LEN / 2 - 0.1), CONTAINER_H / 2 - 0.08, sz * (CONTAINER_W / 2 - 0.08)), Vector3(0.2, 0.17, 0.18), dark)
			Art.box(body, Vector3(sx * (CONTAINER_LEN / 2 - 0.1), -CONTAINER_H / 2 + 0.08, sz * (CONTAINER_W / 2 - 0.08)), Vector3(0.2, 0.17, 0.18), dark)
		for bz in [-0.5, -0.2, 0.2, 0.5]:
			Art.box(body, Vector3(sx * (CONTAINER_LEN / 2 - 0.01), 0, bz), Vector3(0.04, CONTAINER_H - 0.4, 0.04), dark)


## A stack of flattened wrecks: `count` crushed shells, each a little skewed.
func _wreck_stack(base: Vector3, count: int, variant: int, yaw := 0.0, collide := false) -> void:
	var colors := ["6b4a3a", "4a5560", "7a7468", "5a3030", "3f4a3a"]
	var y := 0.0
	var root := Node3D.new()
	root.position = base
	root.rotation.y = yaw
	add_child(root)
	for i in count:
		var h := 0.5 + 0.08 * ((variant + i) % 3)
		var c: String = colors[(variant + i * 2) % colors.size()]
		var slab := Art.box(root, Vector3(0.05 * ((i + variant) % 3 - 1), y + h / 2, 0), Vector3(1.7, h, 3.9), _mat("wreck:" + c))
		slab.rotation.y = 0.06 * ((variant + i) % 5 - 2)
		# Squashed glass line and a wheel stub to read as a car.
		Art.box(slab, Vector3(0, h * 0.25, 0.3), Vector3(1.72, 0.08, 1.6), Art.surface("plastic_dark"))
		if (variant + i) % 2 == 0:
			Art.cylinder(slab, Vector3(0.86, -h * 0.2, -1.2), 0.26, 0.12, Art.surface("tyre"), 8, Vector3(0, 0, PI / 2))
		y += h
	if collide:
		var body := StaticBody3D.new()
		body.collision_layer = Greybox.LAYER_WORLD
		body.collision_mask = 0
		body.position = Vector3(0, y / 2, 0)
		root.add_child(body)
		Greybox.box_shape(body, Vector3.ZERO, Vector3(1.8, y, 4.0))


# --- Building: the hub (Chute, board, crane) ---------------------------------------------

func _build_hub() -> void:
	chute = Chute.new()
	chute.name = "YardChute"
	add_child(chute)
	chute.position = Vector3(0, 0, 2.0)
	# Concrete pad under the hub.
	Art.box(self, Vector3(0, 0.02, -0.6), Vector3(10.0, 0.04, 8.0), Art.surface("concrete"))
	# Quota board on two posts beside the Chute.
	var board := WorkshopProps.QuotaBoard.new()
	board.name = "YardQuotaBoard"
	add_child(board)
	board.position = Vector3(3.6, 2.3, 2.1)
	for px in [2.5, 4.7]:
		Art.solid(self, Vector3(px, 1.5, 2.0), Vector3(0.12, 3.0, 0.12), _mat("post"))
	# Prop's PA horn on a pole.
	Art.cylinder(self, Vector3(-3.0, 3.0, 2.2), 0.05, 6.0, _mat("post"), 6)
	var horn := Art.cylinder(self, Vector3(-3.0, 5.6, 2.45), 0.08, 0.5, Art.paint(Color(0.85, 0.82, 0.7), "painted_metal"), 8, Vector3(-PI / 2 + 0.3, 0, 0), 0.28)
	horn.name = "PAHorn"
	_build_crane()


func _build_crane() -> void:
	var yellow := _mat("crane")
	# Lattice mast: four legs and cross braces every 2 m.
	var mast := Node3D.new()
	mast.name = "CraneMast"
	mast.position = CRANE_POS
	add_child(mast)
	var body := StaticBody3D.new()
	body.collision_layer = Greybox.LAYER_WORLD
	body.collision_mask = 0
	mast.add_child(body)
	Greybox.box_shape(body, Vector3(0, CRANE_HEIGHT / 2, 0), Vector3(1.4, CRANE_HEIGHT, 1.4))
	Art.box(mast, Vector3(0, 0.3, 0), Vector3(2.4, 0.6, 2.4), Art.surface("concrete"))
	for sx in [-0.6, 0.6]:
		for sz in [-0.6, 0.6]:
			Art.box(mast, Vector3(sx, CRANE_HEIGHT / 2, sz), Vector3(0.12, CRANE_HEIGHT, 0.12), yellow)
	for i in int(CRANE_HEIGHT / 2.0):
		var y := 1.0 + i * 2.0
		for side in 4:
			var brace := Art.box(mast, Vector3.ZERO, Vector3(0.06, 2.4, 0.06), yellow)
			var a := side * PI / 2
			brace.position = Vector3(cos(a) * 0.6, y + 1.0, sin(a) * 0.6)
			brace.rotation = Vector3(0, -a, 0.75)
	# The slewing part: cab, jib, counter-jib, and the trolley with its hook.
	jib = Node3D.new()
	jib.name = "Jib"
	jib.position = CRANE_POS + Vector3(0, CRANE_HEIGHT, 0)
	add_child(jib)
	Art.box(jib, Vector3(0, 0.3, 0), Vector3(1.8, 0.6, 1.8), yellow)
	var cab := Art.box(jib, Vector3(0.6, -0.6, 1.0), Vector3(1.3, 1.4, 1.1), Art.paint(Color(0.85, 0.84, 0.8), "painted_metal"))
	Art.box(cab, Vector3(0.2, 0.2, 0.56), Vector3(0.9, 0.6, 0.02), PartLook.glass())
	Art.box(jib, Vector3(JIB_LENGTH / 2, 0.6, 0), Vector3(JIB_LENGTH, 0.8, 0.9), yellow)
	Art.box(jib, Vector3(-3.5, 0.6, 0), Vector3(7.0, 0.6, 0.9), yellow)
	Art.box(jib, Vector3(-6.0, 0.1, 0), Vector3(1.6, 1.2, 1.2), Art.surface("concrete"))  # counterweight
	Art.box(jib, Vector3(0, 2.8, 0), Vector3(0.3, 4.4, 0.3), yellow)  # apex
	for target in [JIB_LENGTH * 0.95, -6.5]:
		var tie := Art.cylinder(jib, Vector3.ZERO, 0.02, 1.0, Art.surface("steel_dark"), 4)
		var top := Vector3(0, 5.0, 0)
		var end := Vector3(target, 1.0, 0)
		tie.position = (top + end) / 2
		tie.scale.y = top.distance_to(end)
		tie.rotation.z = atan2(top.x - end.x, top.y - end.y) * -1.0
	hook = Node3D.new()
	hook.name = "Trolley"
	hook.position = Vector3(12.0, 0.1, 0)
	jib.add_child(hook)
	Art.box(hook, Vector3.ZERO, Vector3(0.8, 0.3, 1.0), Art.surface("steel_dark"))
	Art.cylinder(hook, Vector3(0, -1.0, 0), 0.02, 2.0, _mat("cable"), 4)
	Art.box(hook, Vector3(0, -2.1, 0), Vector3(0.3, 0.3, 0.2), Art.paint(Color(0.8, 0.2, 0.1), "painted_metal"))
	jib.rotation.y = 0.4
	# Warning light on the apex, always on.
	Art.box(jib, Vector3(0, 5.1, 0), Vector3(0.15, 0.15, 0.15), Greybox.mat(Color(1.0, 0.2, 0.1), 3.0, false))


# --- Building: the site office -----------------------------------------------------------

func _build_office() -> void:
	var x0 := OFFICE.position.x
	var z0 := OFFICE.position.y
	var w := OFFICE.size.x
	var d := OFFICE.size.y
	var h := 2.8
	var cx := x0 + w / 2
	var cz := z0 + d / 2
	var wall := _mat("office")
	var t := 0.12
	# Floor, roof, and walls with a door gap in the west wall facing the yard.
	Art.box(self, Vector3(cx, 0.015, cz), Vector3(w, 0.03, d), Art.surface("diamond_plate"))
	var roof := Art.solid(self, Vector3(cx, h + 0.06, cz), Vector3(w + 0.4, 0.12, d + 0.4), _mat("corrugated"))
	roof.name = "OfficeRoof"
	Art.solid(self, Vector3(x0 + w - t / 2, h / 2, cz), Vector3(t, h, d), wall)  # east (back to the Workshop)
	Art.solid(self, Vector3(cx, h / 2, z0 + t / 2), Vector3(w, h, t), wall)
	Art.solid(self, Vector3(cx, h / 2, z0 + d - t / 2), Vector3(w, h, t), wall)
	var gap := 1.3
	var seg := (d - gap) / 2
	Art.solid(self, Vector3(x0 + t / 2, h / 2, z0 + seg / 2), Vector3(t, h, seg), wall)
	Art.solid(self, Vector3(x0 + t / 2, h / 2, z0 + d - seg / 2), Vector3(t, h, seg), wall)
	Art.solid(self, Vector3(x0 + t / 2, h - 0.3, cz), Vector3(t, 0.6, gap), wall)
	# Windows either side of the door (frames only; the glass is grimy).
	for wz in [z0 + seg / 2, z0 + d - seg / 2]:
		var win := Art.box(self, Vector3(x0 - 0.005, 1.6, wz), Vector3(0.02, 0.7, 1.2), PartLook.glass())
		win.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The door back to the Workshop, in the east wall.
	var door := TransitDoor.new()
	door.name = "WorkshopDoor"
	door.back_lot = self
	door.to_yard = false
	add_child(door)
	door.position = Vector3(x0 + w - t, 0.03, cz)
	door.rotation.y = -PI / 2
	# A desk with the catalogue terminal.
	Art.solid(self, Vector3(x0 + 1.0, 0.55, z0 + 0.6), Vector3(1.6, 0.06, 0.8), Art.surface("wood"))
	for lx in [x0 + 0.3, x0 + 1.7]:
		Art.box(self, Vector3(lx, 0.33, z0 + 0.6), Vector3(0.05, 0.5, 0.7), Art.surface("steel_dark"))
	shop_terminal = WorkshopProps.ShopTerminal.new()
	shop_terminal.name = "YardShopTerminal"
	add_child(shop_terminal)
	shop_terminal.position = Vector3(x0 + 1.0, 0.58, z0 + 0.55)
	shop_terminal.rotation.y = 0.0
	# Yard rules on the inside wall facing the door, and on the outside by the door.
	Art.quad(self, Vector3(x0 + w - t - 0.01, 1.6, z0 + d - 1.0), Vector2(0.75, 0.5), _mat("sign"), Vector3(0, -PI / 2, 0))
	Art.quad(self, Vector3(x0 - 0.01, 1.7, z0 + seg + gap + 0.5), Vector2(0.9, 0.6), _mat("sign"), Vector3(0, -PI / 2, 0))
	# A calendar, stuck on the same page as the Workshop's.
	Art.quad(self, Vector3(x0 + w / 2, 1.7, z0 + t + 0.01), Vector2(0.5, 0.75), Art.surface("calendar"))
	# Strip light.
	Art.box(self, Vector3(cx, h - 0.06, cz), Vector3(0.12, 0.05, 1.6), Art.surface("tube"))
	var light := OmniLight3D.new()
	light.position = Vector3(cx, h - 0.4, cz)
	light.light_color = Color(1.0, 0.92, 0.75)
	light.light_energy = 0.8
	light.omni_range = 5.0
	light.add_to_group(&"area_lights")
	add_child(light)
	# A doormat of diamond plate.
	Art.box(self, Vector3(x0 - 0.35, 0.015, cz), Vector3(0.7, 0.03, 1.4), Art.surface("diamond_plate"))


# --- Building: shelters (for the siren) ---------------------------------------------------

func _build_shelters() -> void:
	# The office counts.
	_shelter_zone(Vector3(OFFICE.position.x + OFFICE.size.x / 2, 1.4, OFFICE.position.y + OFFICE.size.y / 2), Vector3(OFFICE.size.x - 0.3, 2.6, OFFICE.size.y - 0.3), "office")
	# Lean-to against the west fence.
	var lean := Vector3(-21.6, 0, 1.0)
	var steel := _mat("post")
	for px in [-1.5, 1.5]:
		for pz in [-3.0, 3.0]:
			Art.solid(self, lean + Vector3(px, 1.25, pz), Vector3(0.1, 2.5 + (0.0 if px < 0 else -0.4), 0.1), steel)
	var roof := Art.box(self, lean + Vector3(0, 2.4, 0), Vector3(3.6, 0.06, 6.8), _mat("corrugated"))
	roof.rotation.z = -0.12
	_shelter_zone(lean + Vector3(0, 1.1, 0), Vector3(3.0, 2.2, 6.0), "lean_to")
	_wreck_stack(lean + Vector3(-1.0, 0, 4.6), 2, 1, PI / 2, true)
	for i in 4:
		Art.cylinder(self, lean + Vector3(0.6 + (i % 2) * 0.05, 0.11 + i * 0.22, -2.2), 0.33, 0.22, Art.surface("tyre"), 12)
	# The crane's generator shed, at the foot of the mast.
	var shed := CRANE_POS + Vector3(-2.8, 0, 0)
	var shed_mat := Art.paint(Color(0.86, 0.66, 0.12), "painted_metal", 2.0)
	Art.solid(self, shed + Vector3(-1.3, 1.2, 0), Vector3(0.1, 2.4, 2.8), shed_mat)
	Art.solid(self, shed + Vector3(0, 1.2, -1.35), Vector3(2.6, 2.4, 0.1), shed_mat)
	Art.solid(self, shed + Vector3(0, 2.45, 0), Vector3(2.9, 0.1, 3.0), _mat("corrugated"))
	Art.box(self, shed + Vector3(-0.6, 0.5, -0.8), Vector3(0.9, 1.0, 0.7), Art.paint(Color(0.3, 0.4, 0.3), "painted_metal"))  # generator
	_shelter_zone(shed + Vector3(0, 1.1, 0.1), Vector3(2.4, 2.2, 2.6), "crane_shed")
	# A container up on blocks, with a canopy built off its side.
	var cont := Vector3(17.5, 0.3, 14.6)
	_container(cont, "5a6e7a")
	for bx in [-2.6, 2.6]:
		Art.box(self, Vector3(cont.x + bx, 0.15, cont.z), Vector3(0.5, 0.3, 2.2), Art.surface("concrete"))
	var canopy := Art.solid(self, cont + Vector3(0, 2.75, -2.4), Vector3(CONTAINER_LEN, 0.08, 2.6), _mat("corrugated"))
	canopy.rotation.x = 0.08
	for px in [-2.8, 2.8]:
		Art.solid(self, cont + Vector3(px, 1.2, -3.55), Vector3(0.1, 2.9, 0.1), steel)
	_shelter_zone(cont + Vector3(0, 0.8, -2.3), Vector3(5.6, 2.2, 2.2), "container_canopy")


func _shelter_zone(center: Vector3, size: Vector3, id: String) -> void:
	var a := Area3D.new()
	a.name = "Shelter_" + id
	a.collision_layer = 0
	a.collision_mask = Greybox.LAYER_PLAYER
	a.monitorable = false
	a.position = center
	a.add_to_group(&"shelters")
	add_child(a)
	Greybox.box_shape(a, Vector3.ZERO, size)
	shelters.append(a)


## True if a world position is under one of the yard's roofs.
func is_sheltered(pos: Vector3) -> bool:
	for s in shelters:
		var shape := (s.get_child(0) as CollisionShape3D).shape as BoxShape3D
		var l := s.to_local(pos)
		var h := shape.size / 2
		if absf(l.x) <= h.x and absf(l.y) <= h.y + 1.0 and absf(l.z) <= h.z:
			return true
	return false


# --- Building: lights and decor ----------------------------------------------------------

func _build_floodlights() -> void:
	# Floodlights on tall poles, left on in broad daylight. They buzz.
	for p in [Vector3(-21, 0, -15), Vector3(21, 0, -15), Vector3(-21, 0, 16), Vector3(10, 0, 16.5)]:
		Art.cylinder(self, p + Vector3(0, 4.0, 0), 0.1, 8.0, _mat("post"), 8)
		var head := Art.box(self, p + Vector3(0, 8.0, 0), Vector3(0.9, 0.5, 0.3), Art.surface("steel_dark"))
		head.look_at(to_global(Vector3(p.x * 0.3, 0, p.z * 0.3)), Vector3.UP)
		Art.box(head, Vector3(0, 0, -0.16), Vector3(0.8, 0.4, 0.02), Greybox.mat(Color(1.0, 0.96, 0.85), 2.5, false))
		var light := SpotLight3D.new()
		light.light_color = Color(1.0, 0.95, 0.82)
		light.light_energy = 1.2
		light.spot_range = 26.0
		light.spot_angle = 40.0
		light.shadow_enabled = false
		light.add_to_group(&"area_lights")
		add_child(light)
		light.look_at_from_position(to_global(p + Vector3(0, 7.8, 0)), to_global(Vector3(p.x * 0.3, 0, p.z * 0.3)), Vector3.UP)


func _build_decor() -> void:
	# Stacks along the inside of the east, west and south fences.
	var spots := [
		[Vector3(-22.4, 0, -12.0), 3, 0.0], [Vector3(-22.4, 0, -7.6), 2, 0.0], [Vector3(-22.4, 0, 8.5), 3, 0.0], [Vector3(-22.4, 0, 13.6), 2, 0.0],
		[Vector3(-14.0, 0, 16.4), 2, PI / 2], [Vector3(-9.5, 0, 16.4), 3, PI / 2], [Vector3(2.0, 0, 16.4), 2, PI / 2], [Vector3(6.5, 0, 16.4), 1, PI / 2],
		[Vector3(22.4, 0, -12.5), 3, 0.0], [Vector3(22.4, 0, -7.8), 2, 0.0], [Vector3(22.4, 0, 7.5), 2, 0.0],
	]
	var v := 0
	for s in spots:
		_wreck_stack(s[0], s[1], v, s[2], true)
		v += 1
	# Beyond the fences: more of the same, fading into the white.
	for i in 22:
		var side := i % 3
		var p: Vector3
		match side:
			0: p = Vector3(_rng.randf_range(-40, 40), 0, _rng.randf_range(22, 48))
			1: p = Vector3(_rng.randf_range(-50, -28), 0, _rng.randf_range(-16, 40))
			_: p = Vector3(_rng.randf_range(28, 50), 0, _rng.randf_range(-16, 40))
		_wreck_stack(p, _rng.randi_range(1, 4), i, _rng.randf() * PI)
	# Oil drums and a pallet of batteries nobody collected.
	for d in [Vector3(-18.6, 0.45, -4.0), Vector3(-18.0, 0.45, -4.5), Vector3(19.0, 0.45, 9.0)]:
		var drum := Greybox.solid(self, d, Vector3(0.6, 0.9, 0.6), Color(0.3, 0.3, 0.32))
		for c in drum.get_children():
			if c is MeshInstance3D:
				c.visible = false
		Art.cylinder(drum, Vector3.ZERO, 0.3, 0.9, Art.paint(Color(0.25, 0.32, 0.45), "painted_metal", 3.0), 12)
	Art.solid(self, Vector3(-17.0, 0.07, 4.0), Vector3(1.2, 0.14, 1.0), Art.surface("wood"))
	for i in 6:
		Art.box(self, Vector3(-17.35 + (i % 3) * 0.35, 0.24, 3.75 + (i / 3) * 0.45), Vector3(0.3, 0.2, 0.22), Art.surface("plastic_dark"))
	# Glimpse spots for the horror director: aisle ends and gaps between the far stacks.
	for p in [Vector3(-30, 0, 4), Vector3(30, 0, -6), Vector3(-6, 0, 30), Vector3(14, 0, 34), Vector3(GATE_X, 0, LANE_Z - 14.0)]:
		var m := Marker3D.new()
		m.position = p
		m.add_to_group(&"glimpse_spots")
		add_child(m)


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


## A door between the Workshop and the yard. Steel, a push bar, a little window you can't
## see anything through.
class TransitDoor extends Node3D:
	var back_lot: BackLot
	var to_yard := true

	func _ready() -> void:
		var frame := Art.paint(Color(0.3, 0.32, 0.3), "painted_metal", 3.0)
		var leaf := Art.paint(Color(0.55, 0.58, 0.55) if to_yard else Color(0.62, 0.6, 0.52), "painted_metal", 3.0)
		var body := Art.solid(self, Vector3(0, 1.05, 0.03), Vector3(1.0, 2.1, 0.06), leaf)
		body.set_meta(&"interact_target", self)
		for sx in [-0.56, 0.56]:
			Art.box(self, Vector3(sx, 1.1, 0.03), Vector3(0.1, 2.2, 0.1), frame)
		Art.box(self, Vector3(0, 2.18, 0.03), Vector3(1.22, 0.1, 0.1), frame)
		Art.box(self, Vector3(0, 1.0, 0.08), Vector3(0.8, 0.05, 0.05), Art.surface("steel"))  # push bar
		Art.box(self, Vector3(0, 1.6, 0.065), Vector3(0.3, 0.3, 0.01), Greybox.mat(Color(0.85, 0.86, 0.85), 0.6, false))
		var sign_text := "BACK LOT" if to_yard else "WORKSHOP"
		Greybox.label(self, sign_text, Vector3(0, 2.0, 0.065), 0.0045, Color(0.1, 0.1, 0.1), 32)

	## The Workshop side stays locked until the key is bought and the shelf has moved.
	func is_open() -> bool:
		if not to_yard:
			return true
		return GameState.owns(&"back_lot_key") and not back_lot.shelf_moving

	func get_prompt(_player) -> String:
		if not is_open():
			return "Locked."
		return "[E] Go out to the Back Lot" if to_yard else "[E] Back to the Workshop"

	func interact(_player) -> void:
		if not is_open():
			Sfx.play_3d(&"door_rattle", global_position + Vector3.UP, -8.0, 1.1)
			return
		back_lot.travel(to_yard)
