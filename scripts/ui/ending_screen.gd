class_name EndingScreen
extends CanvasLayer
## A paused close-up advances one line per fresh input. All endings use full credits.
signal finished

const CREDITS := [
	"ELDRITCH ENGINE CO.",
	"",
	"Creative direction, design, playtesting",
	"Ash",
	"",
	"Built with Claude and Codex",
	"Engine: Godot 4.7 (MIT licence)",
	"Sounds: CC0 recordings, see CREDITS.md",
	"",
	"Voice of the Proprietor",
	"The Proprietor",
	"",
	"",
	"",
	"Thank you for your hard work.",
]
const SCROLL_SPEED := 22.0

var is_showing := false
var to_title := false
var _bg: ColorRect
var _title: Label
var _lines: Label
var _credits: Label
var _hint: Label
var _waiting := false
var _scroll := false
var _scroll_speed := SCROLL_SPEED
var _beats: Array = []
var _ending: Array = []
var _delay := 0.0
var _camera: Camera3D
var _previous: Camera3D
var _world: Workshop
var _old_input := false
var _tween: Tween


func _ready() -> void:
	layer = 7
	process_mode = Node.PROCESS_MODE_ALWAYS
	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg.color = Color(0, 0, 0, 0)
	add_child(_bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 50
	box.offset_right = -50
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 12)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg.add_child(box)
	_title = _label(box, 28)
	_lines = _label(box, 13)
	_credits = Label.new()
	_credits.add_theme_font_size_override("font_size", 12)
	_credits.add_theme_color_override("font_outline_color", Color.BLACK)
	_credits.add_theme_constant_override("outline_size", 4)
	_credits.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_credits.text = "\n".join(CREDITS)
	_credits.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_credits.offset_left = -200
	_credits.offset_right = 200
	_credits.visible = false
	add_child(_credits)
	_caption = preload("res://scripts/ui/pa_caption.gd").new()
	add_child(_caption)
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 10)
	_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.offset_left = -150
	_hint.offset_right = 150
	_hint.offset_top = -30
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.text = "[E] Back to work"
	_hint.visible = false
	add_child(_hint)
	visible = false


func _label(parent: Node, size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.visible_ratio = 0.0
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func stage(world: Workshop, subject: Node3D, eye: Vector3, aim: Vector3, beats: Array, ending := []) -> void:
	_world = world
	_old_input = world.player.input_enabled
	world.player.input_enabled = false
	world.player.tool_view.hide()
	world.hud.hide()
	world.hud.set_process_unhandled_input(false)
	Prop.clear()
	Sfx.tension = 0
	get_tree().paused = true
	is_showing = true
	visible = true
	_previous = get_viewport().get_camera_3d()
	_camera = Camera3D.new()
	add_child(_camera)
	_camera.near = .025
	_camera.fov = 52
	_camera.global_position = subject.to_global(eye)
	_camera.look_at(subject.to_global(aim))
	_camera.make_current()
	var push := _camera.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	push.tween_property(_camera,"fov",48.0,7.0).set_trans(Tween.TRANS_SINE)
	_bg.color = Color(0,0,0,.12)
	_title.text = ""
	_lines.text = ""
	_beats = beats.duplicate()
	_ending = ending
	_hint.add_theme_color_override("font_color",Color("fff1cb"))
	_hint.add_theme_constant_override("outline_size",5)
	_hint.text = "E  /  X     CONTINUE"
	_hint.visible = true
	_next_beat()


func start_descent() -> void:
	_hint.hide()
	var score := AudioStreamPlayer.new()
	add_child(score)
	score.stream = preload("res://assets/score/BeyondTheTeeth.ogg")
	score.volume_db = -6. + linear_to_db(Sfx.get_volume(&"Music"))
	score.play()
	var descent := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	descent.tween_property(_camera,"position",Vector3(0,1.53,-7.34),3.2).set_trans(Tween.TRANS_SINE)
	descent.tween_callback(_next_beat)


func _next_beat() -> void:
	if _beats.is_empty():
		_hint.visible = false
		Prop.queue_finished.emit()
		_hint.text = "E  /  X     RETURN TO WORK"
		if _ending.is_empty():
			_close()
		else:
			play_full(_ending[0],_ending[1],_ending[2],_ending[3])
		return
	_delay = .8
	_hint.modulate.a = 0
	var line: String = _beats.pop_front()
	_caption.text = line
	_caption.visible = true
	if not Prop.muted:
		Prop.line_started.emit(line, Prop.line_duration(line))


var _caption: Label


func _restore() -> void:
	if is_instance_valid(_camera):
		_camera.queue_free()
	if is_instance_valid(_previous):
		_previous.make_current()
	if is_instance_valid(_world):
		_world.hud.subtitle_panel.hide()
		_world.hud.show()
		_world.hud.set_process_unhandled_input(true)
		_world.player.tool_view.show()
		_world.player.input_enabled = _old_input
		_world = null
		Prop.queue_finished.emit()
		get_tree().paused = false


func _exit_tree() -> void:
	if _world != null:
		get_tree().paused = false


## A full ending: fade to `color`, type the title and lines, roll credits, wait for a key.
func play_full(title: String, lines: Array, color: Color, text_color: Color) -> void:
	is_showing = true
	_caption.hide()
	_hint.add_theme_color_override("font_color",text_color)
	visible = true
	_title.text = title
	_title.add_theme_color_override("font_color", text_color)
	_lines.text = "\n\n".join(lines)
	_lines.add_theme_color_override("font_color", text_color.darkened(0.15))
	_credits.text = "\n".join(CREDITS)
	_credits.add_theme_color_override("font_color", text_color)
	var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween = tw
	tw.tween_property(_bg, "color", color, 2.5).from(Color(color, 0.0))
	tw.tween_interval(0.8)
	tw.tween_property(_title, "visible_ratio", 1.0, 1.2).from(0.0)
	tw.tween_interval(0.6)
	tw.tween_property(_lines, "visible_ratio", 1.0, 0.025 * _lines.text.length()).from(0.0)
	tw.tween_interval(4.0)
	tw.tween_property(_title, "modulate:a", 0.0, 1.0)
	tw.parallel().tween_property(_lines, "modulate:a", 0.0, 1.0)
	tw.tween_callback(_start_credits)


func _start_credits() -> void:
	_credits.visible = true
	_credits.position.y = get_viewport().get_visible_rect().size.y + 10.0 if is_inside_tree() else 500.0
	_scroll = true
	if to_title:
		# The descent and the reveal use the first 17 seconds of the minute-long score.
		_scroll_speed = (_credits.position.y + _credits.size.y + 10.) / 43.
		_hint.text = "E  /  X     SKIP CREDITS"
		_hint.show()


func _process(delta: float) -> void:
	_delay = maxf(0,_delay-delta)
	_hint.modulate.a = 1.0 if _delay == 0 else 0.0
	if not _scroll:
		return
	_credits.position.y -= _scroll_speed * delta
	if _credits.position.y + _credits.size.y < -10.0:
		_scroll = false
		_credits.visible = false
		if to_title:
			_return_to_title()
			return
		_waiting = true
		_hint.visible = true


func _return_to_title() -> void:
	is_showing = false
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/title.tscn")


func skip() -> void:
	if to_title:
		_return_to_title()
		return
	if _tween and _tween.is_valid():
		_tween.kill()
	_caption.hide()
	_bg.color.a = 1
	_scroll = false
	_credits.hide()
	_waiting = true
	_hint.visible = true


func _input(event: InputEvent) -> void:
	if Playtest.visible or (event is InputEventKey and event.keycode in [KEY_F9,KEY_F10]):
		return
	if not is_showing:
		return
	get_viewport().set_input_as_handled()
	if event.is_action_pressed(&"interact") and _delay <= 0:
		if _waiting:
			_close()
		elif _scroll:
			skip()
		elif _caption.visible and not to_title:
			_next_beat()


func _close() -> void:
	_caption.hide()
	_waiting = false
	_hint.visible = false
	is_showing = false
	var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(_bg, "color:a", 0.0, 1.2)
	tw.parallel().tween_property(_title, "modulate:a", 0.0, 0.5)
	tw.parallel().tween_property(_lines, "modulate:a", 0.0, 0.5)
	tw.tween_callback(func():
		visible = false
		_title.modulate.a = 1.0
		_lines.modulate.a = 1.0
		_restore()
		finished.emit())
