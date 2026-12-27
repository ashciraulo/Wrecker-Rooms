extends CanvasLayer
## F9 records the last presented game frame. Never captures the desktop.
const Kit = preload("res://scripts/ui/workshop_panel.gd")
const Journal = preload("res://scripts/autoload/playtest_log.gd")
var journal := Journal.new()
var world: Workshop
var panel: PanelContainer
var preview: TextureRect
var note: TextEdit
var include: CheckBox
var status: Label
var frame: Image
var context: Dictionary
var was_paused: bool
var mouse: Input.MouseMode
var focus: Control
var old_scale: float
var old_volume: bool
var charge := 0

func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	GameState.cash_changed.connect(_cash)
	GameState.item_bought.connect(_bought)
	GameState.shift_started.connect(journal.start)
	GameState.clocked_out.connect(func(_day, summary): journal.sample("clock_out",{"summary":summary}))
	GameState.shift_failed.connect(func(_day, reason): journal.sample("failed",{"reason":reason}))
	GameState.shift_time_up.connect(func(_day): journal.event("overtime"))
	GameState.quota_set_completed.connect(func(i): journal.event("lot_complete",{"completed":i+1}))
	GameState.powerup_used.connect(func(id): journal.event("powerup",{"id":id}))
	GameState.tool_equipped.connect(func(tool): journal.event("equip",{"tool":tool.id}))
	Prop.line_started.connect(func(text,_duration): journal.event("pa",{"line":text}))


func watch(ws: Workshop) -> void:
	world = ws
	if not journal.begin():
		push_warning("Could not open playtest log.")
		return
	journal.event("workshop",{"owned":GameState.owned,"fleet":GameState.fleet,"stats":GameState.stats})
	ws.chute.part_consumed.connect(func(part,value):
		journal.event("deposit",{"part":part.def.id,"model":part.car_def_id,"value":value,
			"gofer":part.get_meta("courier",0)}))
	ws.get_node("Horror").director.scare_played.connect(func(id): journal.event("scare",{"id":id}))
	ws.tree_exiting.connect(func():
		journal.event("leave_workshop")
		world = null)


func _cash(_balance: int, amount: int) -> void:
	if amount <= 0:
		charge = -amount
		return
	if GameState.shift_active:
		journal.shift_income += amount
	journal.event("income",{"amount":amount})


func _bought(id: StringName) -> void:
	journal.event("purchase",{"id":id,"cost":charge,"level":GameState.level(id),"fleet":GameState.fleet})
	charge = 0


func _process(delta: float) -> void:
	if not visible and is_instance_valid(world) and not get_tree().paused:
		journal.tick(delta)


func _context() -> Dictionary:
	var scene := get_tree().current_scene
	var data := {"scene":scene.scene_file_path if scene else "", "paused":get_tree().paused,
		"viewport":get_viewport().get_visible_rect().size,"version":journal.version}
	if not is_instance_valid(world):
		return data
	var p := world.player
	var aim := p.get_target()
	var bays := []
	var fleet := []
	for car in world.cars:
		bays.append({"model":car.def.id,"remaining":car.parts.keys()} if is_instance_valid(car) else null)
	for bot in world.gofers:
		fleet.append({"role":bot.role,"state":Gofer.State.keys()[bot.state],"position":bot.global_position})
	data.merge({"position":p.global_position,"look":-p.camera.global_basis.z,"prompt":world.hud.prompt.text,
		"aim":str(aim.get_path()) if is_instance_valid(aim) and aim is Node and aim.is_inside_tree() else "",
		"held":p.held.map(func(part): return part.def.id),"shift_left":GameState.shift_time_left,
		"overtime":GameState.overtime,"bays":bays,"fleet":fleet,"owned":GameState.owned.duplicate(),
		"loose":get_tree().get_node_count_in_group("loose_parts"),"stage":world.get_node("Takeover").stage,
		"shop":world.hud.shop.visible,"goals":world.hud.quota_label.text})
	return data


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if visible:
		if event.keycode == KEY_ESCAPE:
			_close()
		elif event.keycode == KEY_F9 or (event.ctrl_pressed and event.keycode == KEY_ENTER):
			_save()
		elif event.keycode == KEY_F10:
			_export()
		else:
			return
	elif event.keycode == KEY_F9:
		_open()
	elif event.keycode == KEY_F10:
		_export()
	else:
		return
	get_viewport().set_input_as_handled()


func _unhandled_input(_event: InputEvent) -> void:
	if visible:
		get_viewport().set_input_as_handled()


func _open() -> void:
	if visible:
		return
	context = _context()
	frame = get_viewport().get_texture().get_image()
	focus = get_viewport().gui_get_focus_owner()
	mouse = Input.mouse_mode
	was_paused = get_tree().paused
	old_scale = Engine.time_scale
	old_volume = AudioServer.is_bus_mute(0)
	AudioServer.set_bus_mute(0,true)
	Engine.time_scale = 0.
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not panel:
		_build()
	preview.texture = ImageTexture.create_from_image(frame) if frame else null
	include.disabled = not frame
	include.button_pressed = frame != null
	note.clear()
	status.text = "F9   Save and return      Esc   Discard      F10   Export ZIP"
	show()
	note.grab_focus()


func _close() -> void:
	hide()
	preview.texture = null
	frame = null
	Engine.time_scale = old_scale
	AudioServer.set_bus_mute(0,old_volume)
	get_tree().paused = was_paused
	Input.mouse_mode = mouse
	if is_instance_valid(focus) and focus.is_visible_in_tree():
		focus.grab_focus()


func _save() -> bool:
	var words := note.text.strip_edges()
	if not include.button_pressed and words.is_empty():
		status.text = "Write a note or include the screenshot."
		return false
	if not journal.begin() or not journal.report(words,frame if include.button_pressed else null,context):
		status.text = "Couldn't write the report. Check free space and try again."
		return false
	_close()
	return true


func _export() -> void:
	if visible and not _save():
		return
	if is_instance_valid(world) and GameState.shift_active:
		journal.sample("export")
		if not get_tree().paused and not world.hud.shop.visible:
			world.hud.toggle_pause()
	if not journal.begin() or not journal.archive():
		_open()
		status.text = "ZIP failed. Check disk space. Raw logs are in user://playtests."
		return
	var path := ProjectSettings.globalize_path(journal.folder+".zip")
	if OS.shell_show_in_file_manager(path) != OK:
		OS.shell_open(path.get_base_dir())


func _exit_tree() -> void:
	if journal.stream:
		if GameState.shift_active:
			journal.sample("interrupted")
		journal.event("quit")
		if not journal.archive():
			push_warning("Playtest ZIP failed. Raw files retained in user://playtests.")


func _build() -> void:
	var shade := ColorRect.new()
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color("0b0a07df")
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	center.add_child(panel)
	Kit.mount(panel,preload("res://assets/ui/pause.png"))
	panel.get_theme_stylebox("panel").set_content_margin_all(25)
	var skin := panel.get_child(0) as Sprite2D
	panel.resized.connect(func(): skin.scale = panel.size / skin.texture.get_size())
	var v := VBoxContainer.new()
	panel.add_child(v)
	v.add_theme_constant_override("separation",9)
	Kit.plate(v,"PLAYTEST   /   FIELD REPORT")
	var row := HBoxContainer.new()
	v.add_child(row)
	row.add_theme_constant_override("separation",12)
	var left := VBoxContainer.new()
	row.add_child(left)
	preview = TextureRect.new()
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.custom_minimum_size = Vector2(256,144)
	left.add_child(preview)
	include = CheckBox.new()
	include.text = "Include screenshot"
	left.add_child(include)
	note = TextEdit.new()
	note.placeholder_text = "What happened?  (optional)"
	note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	note.custom_minimum_size = Vector2(310,172)
	row.add_child(note)
	status = Label.new()
	status.add_theme_color_override("font_color",Kit.PAPER)
	v.add_child(status)
	var buttons := HBoxContainer.new()
	v.add_child(buttons)
	for spec in [["Discard",_close],["Save & export ZIP",_export],["Save report",_save]]:
		var b := Button.new()
		b.text = spec[0]
		b.pressed.connect(spec[1])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 31
		buttons.add_child(b)
