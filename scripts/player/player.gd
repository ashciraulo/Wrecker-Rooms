class_name Player
extends CharacterBody3D
## First-person mechanic: walk, look, unbolt, carry, throw, and feed the Chute.

signal target_changed(prompt: String)
signal work_progress(value: float, active: bool)
signal hands_changed

const REACH := 2.4
## With the parts magnet, loose parts can be picked up from this far.
const MAGNET_REACH := 7.0
## Aim assist: looking within this distance of a loose part (or a bolt) counts as looking at it,
## so small parts don't need pixel-perfect aim.
const AIM_ASSIST_RADIUS := 0.14
const WALK := 4.0
const SPRINT := 6.5
const ACCEL := 12.0
const JUMP := 4.6
const EYE := 1.6
## How far the camera draws. Every area is fogged out well before this, and the nearest
## other area is ~140 m away, so this stops the renderer drawing areas hundreds of metres
## off behind walls (which it otherwise does whenever they're in front of you).
const VIEW_DISTANCE := 120.0

var mouse_sensitivity := 0.0025
var pad_sensitivity := 3.0
var held: Array[Part] = []
var input_enabled := true

var camera: Camera3D
var hold_point: Node3D
var tool_view: Node3D
var _tool_left: Node3D
var _tool_right: Node3D
var _target: Object
var _prompt := ""
var _working: Array[Bolt] = []
var _highlighted: Array[Bolt] = []
var _tick_accum := 0.0
var _bob := 0.0
var _step_accum := 0.0
var _shake := 0.0
var _work_anim := 0.0
var last_work_time := 0.0
## Interactables with get_hold_time() > 0 need the interact button held (e.g. scrapping a shell).
var _hold_target: Object
## The part a chaining tool (rattle gun) is working through.
var _chain_part: Part
var _hold_t := 0.0
## 0 to 1: how far into the flesh the player is. Tools go down, feet drag.
var wading := 0.0
var _hold_sound: AudioStreamPlayer3D


func _ready() -> void:
	add_to_group(&"player")
	collision_layer = Greybox.LAYER_PLAYER
	collision_mask = Greybox.LAYER_WORLD
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.75
	cs.shape = cap
	cs.position.y = 0.875
	add_child(cs)
	camera = Camera3D.new()
	camera.position.y = EYE
	camera.fov = 75.0
	camera.near = 0.03
	camera.far = VIEW_DISTANCE
	camera.current = true
	add_child(camera)
	hold_point = Node3D.new()
	hold_point.position = Vector3(0, -0.5, -0.95)
	camera.add_child(hold_point)
	tool_view = Node3D.new()
	camera.add_child(tool_view)
	GameState.tool_equipped.connect(_rebuild_tool_view)
	_rebuild_tool_view(GameState.get_tool())


# --- Input -------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if Playtest.visible:
		return
	if not input_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look(event.relative * mouse_sensitivity)
	elif event.is_action_pressed(&"interact"):
		_interact()
	elif event.is_action_pressed(&"drop"):
		drop_one(false)
	elif event.is_action_pressed(&"throw"):
		drop_one(true)
	elif event.is_action_pressed(&"powerup_1") or event.is_action_pressed(&"powerup_2"):
		for pw in GameState.powerups:
			if event.is_action_pressed(pw.action):
				if GameState.use_powerup(pw.id):
					Sfx.play_2d(&"purchase", -8.0, 1.3)
				else:
					Sfx.play_2d(&"deny", -12.0)
	elif event.is_action_pressed(&"tool_next"):
		GameState.cycle_tool(1)
	elif event.is_action_pressed(&"tool_prev"):
		GameState.cycle_tool(-1)
	else:
		for i in 6:
			if event.is_action_pressed(StringName("tool_%d" % (i + 1))):
				var list := GameState.owned_tools()
				if i < list.size():
					GameState.equip(list[i].id)


func _look(delta: Vector2) -> void:
	rotate_y(-delta.x)
	camera.rotation.x = clampf(camera.rotation.x - delta.y, deg_to_rad(-88), deg_to_rad(88))


# --- Movement -----------------------------------------------------------------

func _physics_process(delta: float) -> void:
	var input := Vector2.ZERO
	if input_enabled:
		input = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		var pad_look := Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down")
		if pad_look != Vector2.ZERO:
			_look(pad_look * pad_sensitivity * delta)
	var dir := (global_basis * Vector3(input.x, 0, input.y))
	dir.y = 0
	dir = dir.normalized() * input.length()
	var speed := (SPRINT if Input.is_action_pressed(&"sprint") and input_enabled else WALK) * carry_speed_factor()
	velocity.x = move_toward(velocity.x, dir.x * speed, ACCEL * speed * delta)
	velocity.z = move_toward(velocity.z, dir.z * speed, ACCEL * speed * delta)
	if is_on_floor():
		if input_enabled and Input.is_action_just_pressed(&"jump") and carry_speed_factor() > 0.6:
			velocity.y = JUMP
	else:
		velocity.y -= ProjectSettings.get_setting("physics/3d/default_gravity") * delta
	if is_on_floor() and velocity.y <= 0.0:
		_step_up(Vector3(velocity.x, 0, velocity.z) * delta)
	move_and_slide()
	_update_camera_feel(delta)
	_update_target()
	if not _update_hold(delta):
		_update_work(delta)


# Sweep the capsule first. A short forward probe finds the top of a kerb
# beyond the rounded foot, without spending any horizontal movement twice.
const STEP_HEIGHT := 0.21
var _step_lag := 0.0

func _step_up(motion: Vector3) -> void:
	if motion.length_squared() < 0.000001:
		return
	var start := global_transform
	if not test_move(start, motion):
		return
	var lift := Vector3.UP * STEP_HEIGHT
	if test_move(start, lift):
		return
	var raised := start.translated(lift)
	var probe := motion + motion.normalized() * 0.30
	if test_move(raised, probe):
		return
	var floor_hit := KinematicCollision3D.new()
	if not test_move(raised.translated(probe), -lift, floor_hit):
		return
	if floor_hit.get_normal().dot(Vector3.UP) < cos(floor_max_angle):
		return
	var height := STEP_HEIGHT + floor_hit.get_travel().y
	if height < 0.018 or height > STEP_HEIGHT:
		return
	var step := Vector3.UP * height
	if test_move(start.translated(step), motion):
		return
	global_position += step
	_step_lag += height


func carry_speed_factor() -> float:
	var f := 1.0 - 0.25 * wading
	for p in held:
		match p.def.weight:
			PartDef.Weight.HEAVY: f = minf(f, 0.45)
			PartDef.Weight.MEDIUM:
				if not GameState.owns(&"sack_trolley") and not GameState.owns(&"flatbed_cart"):
					f = minf(f, 0.85)
	return f


func _update_camera_feel(delta: float) -> void:
	var hspeed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and hspeed > 0.5:
		_bob += delta * hspeed * 2.2
		_step_accum += delta * hspeed
		if _step_accum > 1.7:
			_step_accum = 0.0
			Sfx.play_3d(&"step", global_position, -14.0 - 6.0 * wading, 1.0 - 0.4 * wading, 0.15)
			if wading > 0.5:
				Sfx.play_3d(&"chute_swallow", global_position, -21.0, 1.9, 0.25)
	else:
		_bob = lerpf(_bob, roundf(_bob / PI) * PI, delta * 6.0)
	_shake = maxf(_shake - delta * 2.5, 0.0)
	var shake := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * _shake * 0.03
	_step_lag = move_toward(_step_lag, 0.0, delta * 1.8)
	camera.position = Vector3(0, EYE - _step_lag + sin(_bob * 2.0) * 0.035, 0) + shake
	camera.position.x += cos(_bob) * 0.02
	# Tool sway while working.
	if tool_view:
		var t := GameState.get_tool()
		var amp := 0.5 if t.speed < 2.0 else (0.05 if t.chains else 0.18)
		var freq := 7.0 if t.speed < 2.0 else (60.0 if t.chains else 22.0)
		if not _working.is_empty():
			_work_anim += delta * freq
		else:
			_work_anim = lerpf(_work_anim, 0.0, delta * 8.0)
		var swing := sin(_work_anim) * amp if not _working.is_empty() else 0.0
		tool_view.visible = held.is_empty() and wading < 0.95
		tool_view.position.y = -0.7 * wading * wading
		if _tool_right:
			_tool_right.rotation.z = swing
			_tool_right.position.y = -0.32 + sin(_bob * 2.0) * 0.01
		if _tool_left:
			_tool_left.rotation.z = -swing * 0.9
			_tool_left.position.y = -0.32 + sin(_bob * 2.0 + 0.5) * 0.01


func add_shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


# --- Targeting -----------------------------------------------------------------

func _ray() -> Dictionary:
	var from := camera.global_position
	var to := from - camera.global_basis.z * REACH
	var q := PhysicsRayQueryParameters3D.create(from, to, Greybox.LAYER_WORLD | Greybox.LAYER_LOOSE | Greybox.LAYER_BOLTS, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q)


func _resolve(collider: Object) -> Object:
	if collider == null:
		return null
	if collider is Bolt or collider is Part:
		return collider
	if collider.has_meta(&"interact_target"):
		return collider.get_meta(&"interact_target")
	return null


func _update_target() -> void:
	var hit := _ray()
	var target := _resolve(hit.get("collider")) if not hit.is_empty() else null
	if target == null:
		target = _assisted_target(hit)
	if target == null and GameState.owns(&"parts_magnet"):
		target = _magnet_target()
	# Looking at an attached part's body counts as looking at its nearest workable bolt.
	if target is Part and target.attached:
		var nearest := _nearest_bolt(target, hit.position)
		if nearest:
			target = nearest
	_target = target
	var prompt := _prompt_for(target)
	if prompt != _prompt:
		_prompt = prompt
		target_changed.emit(prompt)


## When the crosshair just misses, sweeps a small sphere along the view ray and takes the first
## loose part or bolt it touches, stopping at whatever the plain ray hit (so not through walls).
func _assisted_target(hit: Dictionary) -> Object:
	var from := camera.global_position
	var dir := -camera.global_basis.z
	var dist := REACH
	if not hit.is_empty():
		dist = minf(from.distance_to(hit.position) + AIM_ASSIST_RADIUS * 0.5, REACH)
	var sphere := SphereShape3D.new()
	sphere.radius = AIM_ASSIST_RADIUS
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = sphere
	q.collision_mask = Greybox.LAYER_LOOSE | Greybox.LAYER_BOLTS
	q.exclude = [get_rid()]
	q.transform = Transform3D(Basis.IDENTITY, from)
	q.motion = dir * dist
	var space := get_world_3d().direct_space_state
	var frac := space.cast_motion(q)
	if frac.is_empty() or frac[1] >= 1.0:
		return null
	q.transform.origin = from + dir * dist * frac[1]
	q.motion = Vector3.ZERO
	for r in space.intersect_shape(q, 4):
		var t := _resolve(r.get("collider"))
		if t is Bolt or (t is Part and not t.attached):
			return t
	return null


## A loose part further off than REACH, in reach of the parts magnet.
func _magnet_target() -> Part:
	var from := camera.global_position
	var to := from - camera.global_basis.z * MAGNET_REACH
	var q := PhysicsRayQueryParameters3D.create(from, to, Greybox.LAYER_WORLD | Greybox.LAYER_LOOSE, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return null
	var c = hit.get("collider")
	return c if c is Part and not c.attached else null


func _nearest_bolt(part: Part, point: Vector3) -> Bolt:
	var best: Bolt = null
	var best_d := 0.45
	for b in part.remaining_bolts():
		var d := b.global_position.distance_to(point)
		if d < best_d:
			best_d = d
			best = b
	return best


func _prompt_for(target: Object) -> String:
	if target == null:
		return ""
	if (target is Bolt or (target is Part and not target.attached)) and not GameState.shift_active:
		return "Off the clock"
	if target is Bolt:
		var blocked: Array[String] = target.part.blocked_by()
		if not blocked.is_empty():
			return "Take off the %s first" % " and ".join(blocked).to_lower()
		if target.needs_grinder():
			return "Rusted solid. Needs the angle grinder"
		if target.needs_crowbar():
			return "Glued down for display. Needs the crowbar"
		if not held.is_empty():
			return "Hands full"
		if target.glued:
			return "Pry %s  (%d left)" % [target.part.def.display_name.to_lower(), target.part.remaining_bolts().size()]
		if target.rusted:
			return "Grind %s  (%d left)" % [target.part.def.display_name.to_lower(), target.part.remaining_bolts().size()]
		return "Unbolt %s  (%d left)" % [target.part.def.display_name.to_lower(), target.part.remaining_bolts().size()]
	if target is Part:
		if target.attached:
			var blocked: Array[String] = target.blocked_by()
			if not blocked.is_empty():
				return "Take off the %s first" % " and ".join(blocked).to_lower()
			return "%s  (%d bolts)" % [target.def.display_name, target.remaining_bolts().size()]
		if not target.can_carry():
			return "%s  (needs the engine hoist)" % target.def.display_name
		if slots_free() < target.def.hand_slots():
			return "Hands full"
		return "[E] Pick up %s  $%d" % [target.def.display_name.to_lower(), target.def.value]
	if target.has_method(&"get_prompt"):
		return target.get_prompt(self)
	return ""


func get_target() -> Object:
	return _target


# --- Unbolting -------------------------------------------------------------------

func _update_work(delta: float) -> void:
	var want := input_enabled and Input.is_action_pressed(&"use") and held.is_empty() and GameState.shift_active
	var working: Array[Bolt] = []
	if want and _target is Bolt:
		if _target.needs_tool() != &"":
			if Input.is_action_just_pressed(&"use"):
				Sfx.play_2d(&"deny", -12.0)
				Prop.event("rust_hint" if _target.needs_grinder() else "glue_hint")
		elif _target.is_workable():
			working = bolts_to_work(_target)
		elif not _target.part.blocked_by().is_empty() and Input.is_action_just_pressed(&"use"):
			Sfx.play_2d(&"deny", -12.0)
			Prop.event("blocked_hint")
	# Rattle guns chain: keep the trigger held and they move on to the part's next bolt by
	# themselves, wherever you're aiming.
	if want and working.is_empty() and GameState.get_tool().chains and _chain_part != null \
			and is_instance_valid(_chain_part) and _chain_part.attached and not _chain_part.remaining_bolts().is_empty():
		var next := _chain_part.remaining_bolts().filter(func(b): return b.needs_tool() == &"")
		if not next.is_empty() and next[0].is_workable():
			working = bolts_to_work(next[0])
	if not want:
		_chain_part = null
	elif not working.is_empty():
		_chain_part = working[0].part
	_set_highlights(working)
	_working = working
	if working.is_empty():
		_set_grinding(false, null)
		work_progress.emit(_target.progress if _target is Bolt else 0.0, false)
		return
	last_work_time = GameState.play_time
	var tool := GameState.get_tool()
	var amount := delta / GameState.bolt_time(tool)
	# Sound: spanners creak each quarter turn, ratchets tick fast.
	_tick_accum += amount
	var step := 0.25 if tool.speed < 2.0 else (0.06 if not tool.chains else 0.035)
	if _tick_accum >= step:
		_tick_accum = 0.0
		if tool.chains:
			Sfx.play_3d(&"ratchet_click", working[0].global_position, -9.0, 1.6, 0.1)
		else:
			Sfx.play_3d(&"spanner_turn" if tool.speed < 2.0 else &"ratchet_click", working[0].global_position, -12.0, 1.0, 0.15)
	var primary := working[0]
	var grinding := false
	for b in working:
		grinding = grinding or b.rusted
		if b.work(amount / b.work_factor()):
			add_shake(0.25)
	_set_grinding(grinding, primary)
	work_progress.emit(primary.progress, not primary.removed)


## The bolt being aimed at, plus extra bolts on the same part for dual tools.
func bolts_to_work(primary: Bolt) -> Array[Bolt]:
	var list: Array[Bolt] = [primary]
	var extra := GameState.get_tool().bolts_at_once - 1
	if extra <= 0:
		return list
	var others := primary.part.remaining_bolts().filter(func(b): return b.needs_tool() == &"")
	others.erase(primary)
	others.sort_custom(func(a, b): return a.global_position.distance_squared_to(primary.global_position) < b.global_position.distance_squared_to(primary.global_position))
	for i in mini(extra, others.size()):
		list.append(others[i])
	return list


func _set_highlights(bolts: Array[Bolt]) -> void:
	for b in _highlighted:
		if is_instance_valid(b):
			b.set_highlight(0)
	_highlighted.clear()
	var show: Array[Bolt] = bolts.duplicate()
	if show.is_empty() and _target is Bolt and not _target.removed:
		if _target.is_workable():
			show = bolts_to_work(_target) if held.is_empty() else [_target]
		else:
			_target.set_highlight(2)
			_highlighted.append(_target)
	for b in show:
		b.set_highlight(1)
		_highlighted.append(b)


## Sparks and a grinder whine while cutting rusted bolts.
var _sparks: CPUParticles3D
var _grind_sound: AudioStreamPlayer3D


func _set_grinding(on: bool, bolt: Bolt) -> void:
	if not on:
		if _sparks:
			_sparks.emitting = false
		if _grind_sound and _grind_sound.playing:
			_grind_sound.stop()
		return
	if _sparks == null:
		_sparks = CPUParticles3D.new()
		_sparks.name = "GrinderSparks"
		_sparks.top_level = true
		_sparks.amount = 24
		_sparks.lifetime = 0.35
		_sparks.direction = Vector3.UP
		_sparks.spread = 70.0
		_sparks.initial_velocity_min = 1.5
		_sparks.initial_velocity_max = 3.5
		_sparks.gravity = Vector3(0, -9.0, 0)
		_sparks.scale_amount_min = 0.5
		_sparks.scale_amount_max = 1.0
		var qm := BoxMesh.new()
		qm.size = Vector3(0.012, 0.012, 0.04)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1.0, 0.7, 0.25)
		qm.material = m
		_sparks.mesh = qm
		add_child(_sparks)
		_grind_sound = AudioStreamPlayer3D.new()
		_grind_sound.stream = GrinderSound.stream()
		_grind_sound.volume_db = -10.0
		_grind_sound.unit_size = 4.0
		_grind_sound.bus = &"SFX"
		add_child(_grind_sound)
	_sparks.global_position = bolt.global_position
	_sparks.emitting = true
	_grind_sound.global_position = bolt.global_position
	if not _grind_sound.playing:
		_grind_sound.play()


# --- Carrying ---------------------------------------------------------------------

func slots_free() -> int:
	var used := 0
	for p in held:
		used += p.def.hand_slots()
	return GameState.carry_slots() - used


func _interact() -> void:
	if _target is Part and not _target.attached:
		pick_up(_target)
	elif _target != null and not (_target is Bolt) and not (_target is Part) and _target.has_method(&"interact"):
		if _target.has_method(&"get_hold_time") and _target.get_hold_time() > 0.0:
			_hold_target = _target
			_hold_t = 0.0
			_hold_sound = Sfx.play_3d(&"scrap_charge", _target.global_position + Vector3.UP, -8.0, 1.0 / _target.get_hold_time(), 0.0)
		else:
			_target.interact(self)


## Advances a hold-to-interact. Returns true while a hold is in progress.
func _update_hold(delta: float) -> bool:
	if _hold_target == null:
		return false
	if not is_instance_valid(_hold_target) or _target != _hold_target or not Input.is_action_pressed(&"interact") or not input_enabled:
		_hold_target = null
		work_progress.emit(0.0, false)
		if is_instance_valid(_hold_sound):
			_hold_sound.stop()
			_hold_sound.queue_free()
		return false
	var need: float = _hold_target.get_hold_time()
	if need <= 0.0:
		_hold_target = null
		return false
	_hold_t += delta
	work_progress.emit(minf(_hold_t / need, 0.999), true)
	if _hold_t >= need:
		var t := _hold_target
		_hold_target = null
		work_progress.emit(0.0, false)
		t.interact(self)
	return true


func pick_up(part: Part) -> bool:
	if part.attached or part.held or part.consumed or not GameState.shift_active:
		return false
	if not part.can_carry() or slots_free() < part.def.hand_slots():
		Sfx.play_2d(&"deny", -10.0)
		return false
	part.held = true
	part.freeze = true
	part.collision_layer = 0
	part.collision_mask = 0
	part.reparent(hold_point, true)
	held.append(part)
	_layout_held(true)
	Sfx.play_3d(&"pickup", part.global_position, -6.0, 1.2 - part.def.weight * 0.2)
	hands_changed.emit()
	return true


func _layout_held(animate: bool) -> void:
	for i in held.size():
		var p := held[i]
		var offset := Vector3.ZERO
		if held.size() >= 2:
			offset.x = -0.3 if i % 2 == 0 else 0.3
		var size := p.def.size
		# Push big parts further out and lower so they don't fill the screen.
		# With the trolley, the second pair stacks on top of the first.
		offset.z = -maxf(size.z, size.x) * 0.25
		offset.y = -size.y * 0.2 + (i / 2) * 0.28
		var basis_target := Basis(Vector3.UP, 0.25 if offset.x < 0 else (-0.25 if offset.x > 0 else 0.0))
		if animate:
			var tw := p.create_tween().set_parallel(true)
			tw.tween_property(p, "position", offset, 0.15).set_ease(Tween.EASE_OUT)
			tw.tween_property(p, "quaternion", basis_target.get_rotation_quaternion(), 0.15)
		else:
			p.position = offset
			p.basis = basis_target


func drop_one(throw: bool) -> void:
	if held.is_empty():
		return
	var p: Part = held.pop_back()
	_release(p)
	var forward := -camera.global_basis.z
	var speed := 0.0
	if throw:
		match p.def.weight:
			PartDef.Weight.LIGHT: speed = 7.5
			PartDef.Weight.MEDIUM: speed = 5.0
			_: speed = 1.5
	p.linear_velocity = velocity + forward * speed + Vector3.UP * (1.5 if throw else 0.0)
	if throw:
		p.angular_velocity = Vector3(randf_range(-3, 3), randf_range(-3, 3), randf_range(-3, 3))
		Sfx.play_3d(&"throw", p.global_position, -10.0, 1.1 - p.def.weight * 0.1)
	_layout_held(true)
	hands_changed.emit()


func _release(p: Part) -> void:
	var world := get_parent()
	var xf := p.global_transform
	# Keep the drop point out of walls.
	var from := camera.global_position
	var q := PhysicsRayQueryParameters3D.create(from, xf.origin, Greybox.LAYER_WORLD, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		xf.origin = hit.position + (from - hit.position).normalized() * 0.4
	p.reparent(world, false)
	p.global_transform = xf
	p.held = false
	p.freeze = false
	p.collision_layer = Greybox.LAYER_LOOSE
	p.collision_mask = Greybox.LAYER_WORLD | Greybox.LAYER_LOOSE


func deposit_all(chute: Chute) -> void:
	if held.is_empty():
		return
	var parts: Array[Part] = held.duplicate()
	held.clear()
	hands_changed.emit()
	var i := 0
	for p in parts:
		var xf: Transform3D = p.global_transform
		p.reparent(get_parent(), false)
		p.global_transform = xf
		p.held = false
		var tw := p.create_tween()
		tw.tween_interval(i * 0.12)
		tw.tween_property(p, "global_position", chute.mouth.global_position + Vector3.UP * 0.4, 0.25).set_ease(Tween.EASE_IN_OUT)
		tw.tween_callback(chute.consume.bind(p))
		i += 1


# --- Tool view model ---------------------------------------------------------------

func _rebuild_tool_view(tool: ToolDef) -> void:
	for c in tool_view.get_children():
		c.queue_free()
	_tool_right = _make_tool_mesh(tool)
	_tool_right.position = Vector3(0.28, -0.32, -0.5)
	tool_view.add_child(_tool_right)
	_tool_left = null
	if tool.bolts_at_once > 1:
		_tool_left = _make_tool_mesh(tool)
		_tool_left.position = Vector3(-0.28, -0.32, -0.5)
		_tool_left.scale.x = -1
		tool_view.add_child(_tool_left)


const FINISHES := {
	"steel":["bfbbb0",1.], "oxide":["585954",.85], "mark":["ffe5ad",.3],
	"rubber":["292825",.12], "hide":["664931",.0], "cord":["d39d55",.0],
	"paint":["e79b20",.45]
}


func _make_tool_mesh(tool: ToolDef) -> Node3D:
	var model := "impact" if tool.chains else ("ratchet" if tool.speed >= 2.0 else "spanner")
	var root := Node3D.new()
	var pivot: Node3D = load("res://assets/takeover/%s.glb" % model).instantiate()
	root.add_child(pivot)
	pivot.rotation_degrees = Vector3(23, 8, -13) if tool.chains else Vector3(56, 17, 18)
	pivot.position = Vector3(-.012,.098,.0)
	pivot.scale = Vector3.ONE * (1.04 if tool.chains else 1.25)
	for mesh in pivot.get_children():
		var surface := String(mesh.name).trim_prefix("S0_")
		var finish: Array = FINISHES[surface]
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://scripts/visual/tool_wear.gdshader")
		mat.set_shader_parameter("tint",Color(finish[0]))
		mat.set_shader_parameter("metal",finish[1])
		mat.set_shader_parameter("paint",float(surface == "paint"))
		mesh.material_override = mat
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root


# --- Save support ----------------------------------------------------------------

func get_save_state() -> Dictionary:
	return {
		"pos": [global_position.x, global_position.y, global_position.z],
		"yaw": rotation.y,
		"pitch": camera.rotation.x,
	}


func apply_save_state(d: Dictionary) -> void:
	if d.has("pos"):
		global_position = Vector3(d.pos[0], d.pos[1], d.pos[2])
	rotation.y = d.get("yaw", rotation.y)
	camera.rotation.x = d.get("pitch", 0.0)
