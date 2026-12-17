class_name Oddities
extends Node3D
## Small things that make the player doubt the room (registered as ambient scares by
## Backrooms). None of them hurt; they're there to disorient.
##   stretch()       the room seems to pull away: the view slowly widens, holds, and eases back
##   phantom_door()  a fire door with an EXIT sign is on a wall where there was no door.
##                   It doesn't open. Look away once it's been seen and it's gone
##   echo_steps()    for a minute, your footsteps carry on for a step or two after you stop
##   silence()       every hum and drone in the building drops out for a few seconds

const STRETCH_FOV := 98.0
const ECHO_TIME := 60.0
## A phantom door gives up and vanishes after this long, seen or not.
const DOOR_LIFE := 90.0

var workshop: Node3D
var door: Node3D
var echo_left := 0.0
var _door_seen := false
var _door_age := 0.0
var _was_walking := false
var _amp: AudioEffectAmplify
var _rng := RandomNumberGenerator.new()


func _init(p_workshop: Node3D = null) -> void:
	workshop = p_workshop
	name = "Oddities"


func _ready() -> void:
	_rng.randomize()
	GameState.shift_started.connect(func(_d): remove_door())


func player() -> Player:
	return workshop.player if workshop and "player" in workshop else null


func _process(delta: float) -> void:
	var p := player()
	if p == null:
		return
	if door:
		_door_age += delta
		var dot := view_dot(door.global_position + Vector3.UP * 1.2)
		if dot > 0.6:
			_door_seen = true
		elif (_door_seen and dot < 0.1) or _door_age > DOOR_LIFE or not GameState.shift_active:
			remove_door()
	if echo_left > 0.0:
		echo_left -= delta
		var walking := Vector2(p.velocity.x, p.velocity.z).length() > 1.5 and p.is_on_floor()
		if _was_walking and not walking and Vector2(p.velocity.x, p.velocity.z).length() < 0.3:
			_echo(p)
		_was_walking = walking


# --- The room stretches ---------------------------------------------------------------------

func stretch() -> bool:
	var p := player()
	if p == null or p.camera == null or p.camera.has_meta(&"stretching"):
		return false
	var cam := p.camera
	var base := cam.fov
	cam.set_meta(&"stretching", true)
	var tw := create_tween()
	tw.tween_property(cam, "fov", STRETCH_FOV, 4.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_interval(2.0)
	tw.tween_property(cam, "fov", base, 2.5).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func(): cam.remove_meta(&"stretching"))
	HorrorSounds.play_2d(&"dread_swell", -10.0)
	return true


# --- A door that isn't there ------------------------------------------------------------------

## Candidate spots on the Workshop's walls: [position at the wall's inside face, yaw facing in].
func door_spots() -> Array:
	var spots := []
	# Between the roof posts (at z -6, -2, 2, 6).
	for z in [-4.0, 0.0, 4.0]:
		spots.append([Vector3(-9.98, 0, z), PI / 2])
		spots.append([Vector3(9.98, 0, z), -PI / 2])
	for x in [-7.5, -5.0, -2.5, 0.0, 2.5, 5.0, 7.5]:
		spots.append([Vector3(x, 0, 7.98), PI])
	spots.shuffle()
	return spots


func phantom_door() -> bool:
	var p := player()
	if p == null or door != null or Workshop.area_id_at(p.global_position) != &"workshop":
		return false
	for s in door_spots():
		var pos: Vector3 = s[0]
		var yaw: float = s[1]
		if pos.distance_to(p.global_position) < 5.0 or view_dot(pos + Vector3.UP * 1.2) > 0.0:
			continue
		if not _wall_is_solid(pos, yaw) or _wall_is_busy(pos, yaw):
			continue
		_make_door(pos, yaw)
		return true
	return false


## True if there's plain wall (no opening, nothing in front) across a 2.4 m wide doorway.
func _wall_is_solid(pos: Vector3, yaw: float) -> bool:
	var space := get_world_3d().direct_space_state
	var inward := Vector3(sin(yaw), 0, cos(yaw))
	var across := Vector3(inward.z, 0, -inward.x)
	for a in [-1.2, 0.0, 1.2]:
		for h in [0.4, 1.4, 2.4]:
			var from: Vector3 = pos + inward * 1.2 + across * a + Vector3.UP * h
			var to: Vector3 = pos - inward * 0.3 + across * a + Vector3.UP * h
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, Greybox.LAYER_WORLD))
			if hit.is_empty() or hit.position.distance_to(pos + across * a + Vector3.UP * h) > 0.25:
				return false
	return true


## True if anything is hung on or stood against the wall there (a board, a poster, a shelf):
## any mesh or label in the doorway's space that isn't a whole wall, band or trim.
func _wall_is_busy(pos: Vector3, yaw: float) -> bool:
	var inward := Vector3(sin(yaw), 0, cos(yaw))
	var across := Vector3(inward.z, 0, -inward.x)
	var a := pos + across * 1.15 + Vector3.UP * 0.1
	var b := pos - across * 1.15 + inward * 0.6 + Vector3.UP * 2.9
	var region := AABB(Vector3(minf(a.x, b.x), a.y, minf(a.z, b.z)), Vector3(absf(a.x - b.x), b.y - a.y, absf(a.z - b.z)))
	for n in workshop.find_children("*", "VisualInstance3D", true, false):
		var vi := n as VisualInstance3D
		if vi is Light3D or not vi.is_visible_in_tree() or vi == null:
			continue
		var box := vi.global_transform * vi.get_aabb()
		if not box.intersects(region):
			continue
		# Walls and their bands run the length of the room.
		if maxf(box.size.x, box.size.z) > 8.0:
			continue
		return true
	return false


func _make_door(pos: Vector3, yaw: float) -> void:
	door = Node3D.new()
	door.name = "PhantomDoor"
	add_child(door)
	door.global_position = pos
	door.rotation.y = yaw
	BackroomsKit.fire_doors(door, Vector3(0, 0, 0.04), 1.9, 2.2)
	BackroomsKit.exit_sign(door, Vector3(0, 2.4, 0.12))
	var body := StaticBody3D.new()
	body.collision_layer = Greybox.LAYER_WORLD
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 2.2, 0.12)
	cs.shape = box
	body.position = Vector3(0, 1.1, 0.08)
	body.add_child(cs)
	door.add_child(body)
	var target := PhantomDoorTarget.new()
	target.oddities = self
	door.add_child(target)
	body.set_meta(&"interact_target", target)
	_door_seen = false
	_door_age = 0.0


func remove_door() -> void:
	if door:
		door.queue_free()
		door = null


## What the player's interact ray finds on a phantom door.
class PhantomDoorTarget extends Node3D:
	var oddities: Oddities
	var tries := 0

	func get_prompt(_player) -> String:
		return "[E] Push"

	func interact(_player) -> void:
		tries += 1
		Sfx.play_3d(&"door_rattle", global_position + Vector3.UP, 0.0, 1.1)
		Sfx.play_3d(&"thump", global_position + Vector3.UP, -6.0, 1.2)
		if tries == 1 and not Prop.is_speaking():
			if not Prop.event("phantom_door"):
				Prop.event_random("phantom_door_again")


# --- Echoing footsteps -------------------------------------------------------------------------

func echo_steps() -> bool:
	if echo_left > 0.0:
		return false
	echo_left = ECHO_TIME
	return true


func _echo(p: Player) -> void:
	var back := p.camera.global_basis.z
	back.y = 0.0
	back = back.normalized()
	var n := _rng.randi_range(1, 2)
	for i in n:
		get_tree().create_timer(0.35 + i * 0.42).timeout.connect(func():
			if is_instance_valid(p):
				Sfx.play_3d(&"step", p.global_position + back * (1.4 + i * 0.3), -9.0, 0.95, 0.05))


# --- Silence -------------------------------------------------------------------------------------

func silence() -> bool:
	var idx := AudioServer.get_bus_index(&"Ambience")
	if idx < 0:
		return false
	if _amp == null:
		_amp = AudioEffectAmplify.new()
		AudioServer.add_bus_effect(idx, _amp)
	if _amp.volume_db < -1.0:
		return false
	var tw := create_tween()
	tw.tween_property(_amp, "volume_db", -60.0, 0.25)
	tw.tween_interval(_rng.randf_range(4.0, 6.0))
	tw.tween_property(_amp, "volume_db", 0.0, 2.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	return true


func _exit_tree() -> void:
	# Take the effect off the bus again, so a reloaded world doesn't stack another.
	var idx := AudioServer.get_bus_index(&"Ambience")
	if _amp and idx >= 0:
		for i in range(AudioServer.get_bus_effect_count(idx) - 1, -1, -1):
			if AudioServer.get_bus_effect(idx, i) == _amp:
				AudioServer.remove_bus_effect(idx, i)
		_amp = null


func view_dot(pos: Vector3) -> float:
	var p := player()
	if p == null or p.camera == null:
		return 0.0
	return (-p.camera.global_basis.z).dot((pos - p.camera.global_position).normalized())
