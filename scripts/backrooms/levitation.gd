class_name Levitation
extends Node
## Parts that have come off cars sometimes lift off the floor, turn slowly in the air, and
## drop. Three ways it happens (registered as ambient scares by Backrooms):
##   float_seen()      one to three loose parts in front of the player rise and hang there
##   float_behind()    a part behind the player rises silently and waits until it's looked
##                     at; then it holds a moment longer and drops
##   float_all()       every loose part near the player lifts at once, then they all fall
## A floating part stays pickable; grabbing it ends its float. Gofers leave floating parts
## alone (they're claimed while in the air).

const MIN_DIST := 2.0
const MAX_DIST := 16.0
const RISE_TIME := 1.6
## How long a part behind the player waits to be seen before it gives up and drops.
const BEHIND_TIMEOUT := 30.0

var workshop: Node3D
## Parts in the air: Part -> state dictionary.
var floating: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _hum: AudioStreamPlayer3D


func _init(p_workshop: Node3D = null) -> void:
	workshop = p_workshop
	name = "Levitation"


func _ready() -> void:
	_rng.randomize()


func player() -> Player:
	return workshop.player if workshop and "player" in workshop else null


## Loose parts that could float now, nearest first. seen: only ones the player is looking
## at with a clear line of sight; false: only ones out of view.
func candidates(seen: Variant = true, max_dist := MAX_DIST) -> Array[Part]:
	var p := player()
	var out: Array[Part] = []
	if p == null:
		return out
	for n in get_tree().get_nodes_in_group(&"loose_parts"):
		var part := n as Part
		if part == null or not is_instance_valid(part) or not can_float(part):
			continue
		var dist := part.global_position.distance_to(p.global_position)
		if dist < MIN_DIST or dist > max_dist:
			continue
		if seen is bool:
			var looked := view_dot(part.global_position) > 0.55 and has_line_of_sight(part)
			if seen != looked:
				continue
			if not seen and view_dot(part.global_position) > 0.1:
				continue
		out.append(part)
	out.sort_custom(func(a, b): return a.global_position.distance_squared_to(p.global_position) < b.global_position.distance_squared_to(p.global_position))
	return out


func can_float(part: Part) -> bool:
	if part.attached or part.held or part.consumed or part.freeze or floating.has(part):
		return false
	if part.has_meta(&"claimed_by"):
		var c = part.get_meta(&"claimed_by")
		if c != null and is_instance_valid(c):
			return false
	return part.linear_velocity.length() < 0.3


## Lifts parts into the air. rise: metres, hover: seconds in the air before dropping
## (INF = until seen, see float_behind).
func lift(part: Part, rise: float, hover: float, delay := 0.0, wait_until_seen := false) -> void:
	part.set_meta(&"claimed_by", self)
	part.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	part.freeze = true
	part.linear_velocity = Vector3.ZERO
	part.angular_velocity = Vector3.ZERO
	var axis := Vector3(_rng.randf_range(-0.4, 0.4), 1.0, _rng.randf_range(-0.4, 0.4)).normalized()
	floating[part] = {"t": -delay, "base": part.global_position, "basis": part.global_basis, "rise": rise,
		"hover": hover, "axis": axis, "spin": _rng.randf_range(0.25, 0.7) * (1.0 if _rng.randf() < 0.5 else -1.0),
		"phase": _rng.randf() * TAU, "wait_seen": wait_until_seen, "seen_t": -1.0}


func _process(delta: float) -> void:
	for part in floating.keys():
		if not is_instance_valid(part):
			floating.erase(part)
			continue
		var s: Dictionary = floating[part]
		if part.held or part.consumed:
			# Picked up mid-air: it's the player's now.
			_unclaim(part)
			floating.erase(part)
			continue
		s.t += delta
		if s.t < 0.0:
			continue
		var up: float = smoothstep(0.0, RISE_TIME, s.t) * s.rise
		var bob: float = sin(s.t * 1.6 + s.phase) * 0.06 * minf(s.t / RISE_TIME, 1.0)
		part.global_position = s.base + Vector3.UP * (up + bob)
		part.global_basis = s.basis.rotated(s.axis, s.spin * s.t).orthonormalized()
		var done: bool = s.t > RISE_TIME + s.hover
		if s.wait_seen:
			if s.seen_t < 0.0 and s.t > RISE_TIME and view_dot(part.global_position) > 0.8 and has_line_of_sight(part):
				s.seen_t = s.t
			done = (s.seen_t >= 0.0 and s.t > s.seen_t + 0.8) or s.t > BEHIND_TIMEOUT
		if done:
			drop(part)


## Lets a floating part fall.
func drop(part: Part) -> void:
	floating.erase(part)
	_unclaim(part)
	if not is_instance_valid(part) or part.held or part.consumed:
		return
	part.freeze = false
	part.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	part.linear_velocity = Vector3.DOWN * 0.5
	part.angular_velocity = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1))


func drop_all() -> void:
	for part in floating.keys():
		drop(part)


func _unclaim(part: Part) -> void:
	if is_instance_valid(part) and part.has_meta(&"claimed_by") and part.get_meta(&"claimed_by") == self:
		part.remove_meta(&"claimed_by")


func is_floating(part: Part) -> bool:
	return floating.has(part)


# --- The scares -----------------------------------------------------------------------------

## One to three parts in front of the player rise and hang for a few seconds.
func float_seen() -> bool:
	var parts := candidates(true)
	if parts.is_empty():
		return false
	var n := mini(parts.size(), _rng.randi_range(1, 3))
	for i in n:
		lift(parts[i], _rng.randf_range(0.6, 1.4), _rng.randf_range(4.0, 7.0), i * 0.5)
	_sound(parts[0].global_position)
	return true


## A part behind the player rises without a sound and waits to be noticed.
func float_behind() -> bool:
	var parts := candidates(false, 12.0)
	if parts.is_empty():
		return false
	var part: Part = parts[0]
	lift(part, _rng.randf_range(1.2, 1.7), 0.0, 0.0, true)
	# One faint knock so there's a reason to turn round.
	get_tree().create_timer(2.5).timeout.connect(func():
		if is_instance_valid(part) and floating.has(part):
			Sfx.play_3d(&"pipe_tick", part.global_position, -6.0, 0.6, 0.05))
	return true


## Every loose part near the player lifts at once, hangs, and they all come down together.
func float_all() -> bool:
	var parts := candidates(null, 20.0)
	if parts.size() < 3:
		return false
	var hover := _rng.randf_range(5.0, 7.0)
	for i in mini(parts.size(), 24):
		var part: Part = parts[i]
		# All land at the same moment, whatever their delay.
		var delay := _rng.randf_range(0.0, 0.8)
		lift(part, _rng.randf_range(0.8, 1.8), hover - delay, delay)
	_sound(player().global_position + Vector3.UP * 2.0, 2.0)
	return true


func view_dot(pos: Vector3) -> float:
	var p := player()
	if p == null or p.camera == null:
		return 0.0
	return (-p.camera.global_basis.z).dot((pos - p.camera.global_position).normalized())


func has_line_of_sight(part: Part) -> bool:
	var p := player()
	if p == null or not p.is_inside_tree():
		return false
	var from := p.camera.global_position
	var q := PhysicsRayQueryParameters3D.create(from, part.global_position, Greybox.LAYER_WORLD, [p.get_rid(), part.get_rid()])
	return p.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _sound(pos: Vector3, volume := -4.0) -> void:
	HorrorSounds.play(&"dread_swell", pos, volume, 1.3)
