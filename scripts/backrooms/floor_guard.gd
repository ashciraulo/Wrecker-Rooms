extends Node
## Ordinary void escapes restore the last supported stance. Scripted falls
## temporarily take over movement without ever disabling the level colliders.
const DROP_TIME := 2.4
const HOME := Vector3(0,.06,5)
var ws: Workshop
var player: Player
var safe := HOME
var remaining := 0.0
var _pitch := 0.0
var _sample := 0.0
var _director: HorrorDirector
var _detour: Detours


func setup(world: Workshop) -> void:
	ws = world
	player = ws.player
	_director = HorrorDirector.find(get_tree())
	_detour = ws.get_node("Backrooms").detours


func _supported(pos: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(pos + Vector3.UP*.18, pos - Vector3.UP*.3, Greybox.LAYER_WORLD)
	var hit := player.get_world_3d().direct_space_state.intersect_ray(ray)
	return not hit.is_empty() and hit.collider is StaticBody3D and hit.normal.y > .85


func _physics_process(delta: float) -> void:
	if remaining > 0:
		remaining = maxf(0, remaining-delta)
		var elapsed := DROP_TIME - remaining
		player.global_position = safe - Vector3.UP * (6.0 * elapsed * elapsed)
		player.camera.rotation.x = lerpf(_pitch, 1.2, smoothstep(.12,1.6,elapsed))
		ws._fade.color.a = smoothstep(.75,1.95,elapsed)
		if remaining == 0:
			player.global_position = safe
			player.camera.rotation.x = _pitch
			player.velocity = Vector3.ZERO
			player.set_physics_process(true)
			player.input_enabled = true
			player.add_shake(.35)
			Sfx.play_2d(&"thump",-6,.82)
			_director.end_threat(&"floor_drop")
			_director.calm_down()
			ws._fade.color.a = 0
			ws._fade.hide()
		return
	var pos := player.global_position
	# Detours intentionally teleport to an isolated level at y = -150.
	if _detour.active:
		if pos.y < Detours.ORIGIN.y - 3:
			player.velocity = Vector3.ZERO
			_detour.finish(player)
		return
	if pos.y < safe.y - 3.5 and not _supported(pos):
		player.global_position = safe if _supported(safe) else HOME
		player.velocity = Vector3.ZERO
		player.reset_physics_interpolation()
		ws.sync_areas()
		return
	_sample -= delta
	if _sample > 0 or not player.is_on_floor() or not player.input_enabled:
		return
	_sample = .1
	if not _supported(pos):
		return
	safe = pos + Vector3.UP*.04
	if not GameState.shift_active or GameState.shift_time_left < 60 or _director.is_quiet() or ws._fade.visible:
		return
	if Prop.is_speaking() or not player.held.is_empty() or GameState.any_powerup_active():
		return
	var room := ws.player_area()
	if room == &"back_lot":
		var yard := ws.back_lot.to_local(pos)
		if absf(yard.z-BackLot.LANE_Z) < 2 and absf(yard.x-BackLot.GATE_X) > 30:
			_drop("yard")
	elif room == &"quarters":
		var hall := ws.get_area(room).to_local(pos)
		if hall.z < -53 and hall.z > -60 and absf(hall.x) < Quarters.CORR:
			_drop("quarters")


func _drop(place: String) -> void:
	var key := "floor_drop." + place
	if GameState.flags.get(key,false):
		return
	GameState.flags[key] = true
	remaining = DROP_TIME
	_pitch = player.camera.rotation.x
	_director.begin_threat(&"floor_drop")
	player.input_enabled = false
	player.velocity = Vector3.ZERO
	player.set_physics_process(false)
	ws._fade.show()
	Sfx.play_2d(&"building_creak",-4,.62)
