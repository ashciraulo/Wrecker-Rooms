class_name ExitHallway
extends Node3D
## The way out that isn't. Every so often one of the Workshop's roller doors rolls up on
## its own, and behind it is a big yellow hallway with green EXIT signs and a pair of fire
## doors at the far end. Walk towards them and the hallway quietly loops: past LOOP_AT the
## player is moved back one PERIOD (the hallway repeats exactly every PERIOD metres, so it
## can't be seen), and the fire doors keep their distance. Prop reminds the player they
## can't leave yet. Turn round and the Workshop is right there, however far they walked.
##
## The node sits on the door in the Workshop's back wall, local -Z pointing down the
## hallway. Opening is booked once per shift from day 2 (OPEN_CHANCE); the door stays up
## for OPEN_TIME and only rolls down while the player is back in the Workshop.

signal opened
signal closed
signal looped(count: int)

const CELL := 6.0
const HEIGHT := 4.5
const DOOR_WIDTH := 3.2
const DOOR_HEIGHT := 3.5
## The hallway repeats every PERIOD metres from SIGN_START on.
const PERIOD := 12.0
const SIGN_START := 6.0
## Depth past which the player is sent back one PERIOD (only while looking ahead, or
## anyway once LOOP_FORCE is passed).
const LOOP_AT := 42.0
const LOOP_FORCE := LOOP_AT + PERIOD
## Built length. Has to cover LOOP_FORCE plus the fire doors' furthest distance.
const LENGTH := 108.0
## The fire doors start this deep and stay at least DOOR_LEAD ahead of the player.
const DOOR_START := 46.0
const DOOR_LEAD := 34.0
const FIRST_DAY := 2
const OPEN_CHANCE := 0.6
const OPEN_TIME := Vector2(50.0, 80.0)
## Where in the shift the opening is booked (fraction of shift length).
const OPEN_WINDOW := Vector2(0.15, 0.7)

var workshop: Node3D
var hall: Node3D
var panel: StaticBody3D
var fire_doors: Node3D
var lights: Array[OmniLight3D] = []
var is_open := false
var moving := false
## Times the player has been looped this visit.
var loops := 0
## Shift seconds until the booked opening; INF when none.
var open_due := INF
var _shift_clock := 0.0
var _close_at := 0.0
var _door_depth := DOOR_START
var _was_inside := false
var _nag_cooldown := 0.0
var _rng := RandomNumberGenerator.new()
var _hum: AudioStreamPlayer3D


func _init(p_workshop: Node3D = null) -> void:
	workshop = p_workshop
	name = "ExitHallway"


func _ready() -> void:
	_rng.randomize()
	_build()
	GameState.shift_started.connect(_on_shift_started)


func _build() -> void:
	# The roller door itself: solid while shut.
	panel = StaticBody3D.new()
	panel.name = "RollerDoor"
	panel.collision_layer = Greybox.LAYER_WORLD
	panel.collision_mask = 0
	panel.position = Vector3(0, DOOR_HEIGHT * 0.5, 0.05)
	add_child(panel)
	Art.box(panel, Vector3.ZERO, Vector3(DOOR_WIDTH, DOOR_HEIGHT, 0.08), Art.surface("roller_door"))
	Art.box(panel, Vector3(0, -DOOR_HEIGHT * 0.5 + 0.5, 0.07), Vector3(0.3, 0.04, 0.05), Art.surface("steel"))
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(DOOR_WIDTH, DOOR_HEIGHT, 0.3)
	shape.shape = box
	panel.add_child(shape)

	hall = Node3D.new()
	hall.name = "Hall"
	add_child(hall)
	# Cells run from just behind the wall down -Z. Cell z index k is centred at -(k+0.5)*CELL.
	var cells := []
	var count := int(LENGTH / CELL)
	for k in count:
		cells.append(Vector2i(0, -k))
	var inner := Node3D.new()
	inner.position = Vector3(0, 0, -CELL * 0.5)
	hall.add_child(inner)
	lights = BackroomsKit.build_cells(inner, cells, CELL, HEIGHT, {Vector2i(0, 0): [Vector2i(0, 1)]}, 2, 1.0)
	# The near end: wall round the door opening (the Workshop wall covers it from the other side).
	var z := -0.12
	var side_w := (CELL - DOOR_WIDTH) * 0.5
	for sx in [-1.0, 1.0]:
		Art.solid(hall, Vector3(sx * (DOOR_WIDTH * 0.5 + side_w * 0.5), HEIGHT * 0.5, z), Vector3(side_w, HEIGHT, 0.1), BackroomsKit.mat("wallpaper"))
	Art.solid(hall, Vector3(0, DOOR_HEIGHT + (HEIGHT - DOOR_HEIGHT) * 0.5, z), Vector3(DOOR_WIDTH, HEIGHT - DOOR_HEIGHT, 0.1), BackroomsKit.mat("wallpaper"))
	# Exit signs, one per PERIOD, every one pointing on down the hall.
	var d := SIGN_START
	while d < LENGTH:
		BackroomsKit.exit_sign(hall, Vector3(0, HEIGHT - 0.95, -d))
		d += PERIOD
	# The fire doors at the end, in a wall that fills the hall and hides what's past it.
	fire_doors = Node3D.new()
	fire_doors.name = "EndWall"
	hall.add_child(fire_doors)
	var end_mat := BackroomsKit.mat("wallpaper")
	for sx in [-1.0, 1.0]:
		Art.box(fire_doors, Vector3(sx * (CELL * 0.25 + 0.6), HEIGHT * 0.5, 0), Vector3(CELL * 0.5 - 1.2, HEIGHT, 0.2), end_mat)
	Art.box(fire_doors, Vector3(0, 2.4 + (HEIGHT - 2.4) * 0.5, 0), Vector3(2.4, HEIGHT - 2.4, 0.2), end_mat)
	BackroomsKit.fire_doors(fire_doors, Vector3(0, 0, 0.02), 2.2, 2.3)
	BackroomsKit.exit_sign(fire_doors, Vector3(0, 2.55, 0.15))
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.5, 1.0, 0.6)
	glow.light_energy = 0.8
	glow.omni_range = 5.0
	glow.position = Vector3(0, 2.8, 0.8)
	fire_doors.add_child(glow)
	_place_end(DOOR_START)
	hall.visible = false


func _place_end(depth: float) -> void:
	_door_depth = depth
	fire_doors.position = Vector3(0, 0, -depth)


# --- Opening and closing ------------------------------------------------------------------

func _on_shift_started(day: int) -> void:
	_shift_clock = 0.0
	open_due = INF
	if day >= FIRST_DAY and _rng.randf() < OPEN_CHANCE:
		open_due = GameState.shift_length() * _rng.randf_range(OPEN_WINDOW.x, OPEN_WINDOW.y)


func open(hold := -1.0) -> void:
	if is_open or moving:
		return
	is_open = true
	moving = true
	loops = 0
	_place_end(DOOR_START)
	hall.visible = true
	_close_at = _shift_clock + (hold if hold > 0.0 else _rng.randf_range(OPEN_TIME.x, OPEN_TIME.y))
	_roll_sound()
	var tw := create_tween()
	tw.tween_method(_set_rolled, 0.0, 1.0, 3.2).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func():
		moving = false
		_door_shape().disabled = true
		opened.emit())
	_hum_on(true)
	var p := player()
	if p and not Prop.is_speaking() and GameState.flags.get("said.exit_hall_open", false) == false:
		get_tree().create_timer(3.5).timeout.connect(func(): Prop.event("exit_hall_open"))


func close() -> void:
	if not is_open or moving:
		return
	moving = true
	_door_shape().disabled = false
	_roll_sound()
	var tw := create_tween()
	tw.tween_method(_set_rolled, 1.0, 0.0, 2.6).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func():
		moving = false
		is_open = false
		hall.visible = false
		_hum_on(false)
		Sfx.play_3d(&"thump", global_position + Vector3.UP, -2.0, 0.7)
		closed.emit())


## Rolls the door up into its drum: 0 shut, 1 fully up. The top edge stays put.
func _set_rolled(f: float) -> void:
	var h := maxf(DOOR_HEIGHT * (1.0 - f), 0.02)
	panel.scale.y = h / DOOR_HEIGHT
	panel.position.y = DOOR_HEIGHT - h * 0.5
	panel.visible = f < 0.995


func _door_shape() -> CollisionShape3D:
	for c in panel.get_children():
		if c is CollisionShape3D:
			return c
	return null


func _roll_sound() -> void:
	for i in 5:
		get_tree().create_timer(i * 0.55).timeout.connect(func():
			Sfx.play_3d(&"door_rattle", global_position + Vector3.UP * 2.5, 2.0, 0.75 + i * 0.03, 0.05))


func _hum_on(on: bool) -> void:
	if on and _hum == null:
		_hum = Sfx.make_loop_3d(&"amb_fluoro", -6.0, 6.0, 40.0)
		if _hum:
			hall.add_child(_hum)
			_hum.position = Vector3(0, HEIGHT - 0.5, -8.0)
			_hum.play()
	elif not on and _hum:
		_hum.queue_free()
		_hum = null


# --- The loop -----------------------------------------------------------------------------

func player() -> Player:
	return workshop.player if workshop and "player" in workshop else null


## How far down the hallway a world point is (negative: still in the Workshop).
func depth_of(pos: Vector3) -> float:
	return -to_local(pos).z


func player_inside() -> bool:
	var p := player()
	if p == null:
		return false
	var l := to_local(p.global_position)
	return -l.z > 0.0 and absf(l.x) < CELL * 0.5 + 0.5


func _process(delta: float) -> void:
	_nag_cooldown -= delta
	if GameState.shift_active:
		_shift_clock += delta
	var p := player()
	if p == null:
		return
	if not is_open:
		if _shift_clock >= open_due and _can_open_now():
			open_due = INF
			open()
		return
	var inside := player_inside()
	if inside and not _was_inside:
		loops = 0
	_was_inside = inside
	if inside:
		_update_loop(p)
	elif not moving and (_shift_clock >= _close_at or not GameState.shift_active or GameState.shift_time_left <= 0.0):
		close()


func _can_open_now() -> bool:
	if not GameState.shift_active or GameState.shift_time_left < 60.0 or Prop.is_speaking():
		return false
	var dir := HorrorDirector.find(get_tree())
	if dir and not dir.threats.is_empty():
		return false
	# Only while the player's in the Workshop proper, to see and hear it.
	var p := player()
	return p != null and Workshop.area_id_at(p.global_position) == &"workshop" and not player_inside()


func _update_loop(p: Player) -> void:
	var d := depth_of(p.global_position)
	# The doors never come closer, and stay DOOR_LEAD ahead of a player walking at them.
	if d + DOOR_LEAD > _door_depth:
		_place_end(d + DOOR_LEAD)
	var ahead := (-p.camera.global_basis.z).dot(-global_basis.z) > 0.25
	if d > LOOP_FORCE or (d > LOOP_AT and ahead):
		p.global_position += global_basis.z * PERIOD
		_place_end(_door_depth - PERIOD)
		loops += 1
		looped.emit(loops)
		_nag()
	elif d > 14.0 and _nag_cooldown <= 0.0 and loops == 0:
		_nag()


func _nag() -> void:
	if Prop.is_speaking() or _nag_cooldown > 0.0:
		return
	_nag_cooldown = 9.0
	if loops == 0:
		if not Prop.event("exit_hall_first"):
			Prop.event_random("exit_hall_nag")
	elif loops < 5:
		Prop.event_random("exit_hall_nag")
	else:
		Prop.event_random("exit_hall_insist")
