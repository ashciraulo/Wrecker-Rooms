extends Node
## Renders the horror beats to PNG for review. Needs a display (xvfb-run in the cloud):
##   godot --rendering-driver opengl3 --audio-driver Dummy res://tools/capture_horror.tscn -- out=/tmp/horror

var out_dir := "/tmp/horror"
var ws
var h: WorkshopHorror


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out_dir = a.substr(4)
	DirAccess.make_dir_recursive_absolute(out_dir)
	Prop.muted = true
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _view(pos: Vector3, yaw: float, pitch: float) -> void:
	var p: Player = ws.player
	p.global_position = pos
	p.rotation.y = deg_to_rad(yaw)
	p.camera.rotation.x = deg_to_rad(pitch)
	p.velocity = Vector3.ZERO


func _shot(name: String) -> void:
	await _frames(10)
	get_viewport().get_texture().get_image().save_png("%s/horror_%s.png" % [out_dir, name])
	print("saved ", name)


const LURK_VIEWS := [[Vector3(0, 0.05, 5), Vector3(-7, 1.6, -2)], [Vector3(0, 0.05, 5), Vector3(7, 1.6, -2)],
	[Vector3(0, 0.05, 5), Vector3(0, 1.6, -7)], [Vector3(-3, 0.05, 4), Vector3(4, 1.6, -6)],
	[Vector3(3, 0.05, 4), Vector3(-4, 1.6, -6)], [Vector3(0, 0.05, -5.5), Vector3(0, 1.6, 7)]]
var _view_i := 0


func _look_at(target: Vector3) -> void:
	var p: Player = ws.player
	var v := target - p.global_position
	p.rotation.y = atan2(-v.x, -v.z)
	var c := p.global_position + Vector3.UP * 1.6
	p.camera.rotation.x = atan2(target.y - c.y, Vector2(v.x, v.z).length())


func _spawn(mode: OvertimeLurker.Mode) -> OvertimeLurker:
	for i in LURK_VIEWS.size():
		var v = LURK_VIEWS[(_view_i + i) % LURK_VIEWS.size()]
		ws.player.global_position = v[0]
		_look_at(v[1])
		await _frames(2)
		if h._lurk(mode):
			_view_i += i + 1
			return h.lurker
	return null


func _lurker_shot(mode: OvertimeLurker.Mode, label: String) -> void:
	var l := await _spawn(mode)
	if l == null:
		print("no spot for ", label)
		return
	l.set_process(false)
	if mode == OvertimeLurker.Mode.CROSS:
		l.figure.global_position = l.figure.global_position.lerp(l.cross_to, 0.5)
	_look_at(l.look_point() + Vector3(0, -0.3, 0))
	await _shot("lurk_" + label)
	l.queue_free()
	await _frames(1)


func _run() -> void:
	ws = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await _frames(30)
	ws.hud.visible = false
	h = ws.get_node("Horror")
	h.director.auto_scares = false
	h.director.failure_hold = -1.0
	GameState.day = 3
	GameState.start_shift()

	# The house rule above the radio.
	_view(Vector3(8.2, 0.05, 1.6), -90.0, -8.0)
	await _shot("radio_sign")

	# Someone at a high window.
	_view(Vector3(2.0, 0.05, 1.0), 0.0, 8.0)
	await _frames(3)
	h.director.play(&"window_glimpse")
	await _shot("window_glimpse")
	var g = ws.get_node_or_null("Glimpse")
	if g:
		g.queue_free()

	# The Overtime on the floor mid-shift (OvertimeLurker): each sighting, frozen the moment
	# the player turns to look at it.
	for m in [[OvertimeLurker.Mode.PEEK, "peek"], [OvertimeLurker.Mode.PEEK, "peek_2"],
			[OvertimeLurker.Mode.STAND, "stand"], [OvertimeLurker.Mode.CROSS, "cross"]]:
		await _lurker_shot(m[0], m[1])
	var l := await _spawn(OvertimeLurker.Mode.CHARGE)
	if l:
		_look_at(l.look_point())
		await _frames(2)
		l._noticed()
		l._stare_left = 0.0
		await get_tree().create_timer(0.45).timeout
		l.set_process(false)
		await _shot("lurk_charge")
		l.queue_free()

	# Overtime: lights going out, the clock's emergency light.
	GameState.shift_time_left = 0.01
	await _frames(3)
	h.overtime.advance_to(OvertimeThreat.CALL_DELAY + 0.1)
	await get_tree().create_timer(OvertimeThreat.BLACKOUT_TIME * 0.5).timeout
	_view(Vector3(0, 0.05, 2.0), 0.0, -4.0)
	await _shot("overtime_half_dark")
	await get_tree().create_timer(OvertimeThreat.BLACKOUT_TIME * 0.5 + 0.5).timeout
	_view(Vector3(1.8, 0.05, 5.0), 180.0, 4.0)
	await _shot("overtime_clock")
	h.overtime.advance_to(OvertimeThreat.ARRIVE_AT + 0.1)
	var fig: OvertimeFigure = h.overtime.figure
	fig.hunting = false
	fig.appear(Vector3(1.0, 0, -3.5), Vector3(1.5, 0, 4))
	_view(Vector3(1.5, 0.05, 4.0), 0.0, 4.0)
	await _shot("overtime_arrives")
	fig.appear(Vector3(1.4, 0, 1.6), Vector3(1.5, 0, 4))
	await _shot("overtime_close")
	fig.hunting = true
	fig.global_position = ws.player.global_position + Vector3(0, 0, -1.0)
	await get_tree().create_timer(0.25).timeout
	await _shot("jumpscare")
	await get_tree().create_timer(4.0).timeout
	await _shot("failure_screen")
	get_tree().quit()
