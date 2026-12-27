extends Node3D
## A static display bay with its own camera. No player, shift, save or scare processing.
class Bay extends Workshop:
	func _ready() -> void:
		_build_environment()
		_build_room()
		_build_props()
		var car := Car.new()
		add_child(car)
		car.build(car_def(&"old_ute"), [&"bull_bar"], Color("af452a"))
		car.position = Vector3(0,0,-3)
		car.rotation.y = -PI/2
		for light in get_children():
			if light is OmniLight3D:
				light.light_energy *= .27
		var red := OmniLight3D.new()
		add_child(red)
		red.position = Vector3(-2,1.7,-1.5)
		red.light_color = Color("ff4317")
		red.light_energy = 3.
		red.omni_range = 6.

		for child in get_children():
			if child is WorldEnvironment:
				child.environment.ambient_light_energy = .22
				child.environment.fog_density = .046
		# A pair of caged driving lamps on the bumper of the display vehicle.
		var dims := CarBody.dims(car.def)
		var shadow := _falloff(car,Vector3(0,.013,0),Vector2(6.8,3.4),Color("070301ee"))
		shadow.rotation.x = -PI/2
		var glass := Greybox.mat(Color("ffebba"),2.,false)
		for side in [-1,1]:
			var mount := Vector3(dims.nose+.07,dims.belt-.14,side*.72)
			var axis := Vector3(0,0,PI/2)
			Art.cylinder(car,mount,.153,.132,Art.surface("steel_dark"),20,axis)
			Art.cylinder(car,mount+Vector3.RIGHT*.072,.125,.019,glass,20,axis)
			for y in [-.056,0,.056]:
				Art.box(car,mount+Vector3(.085,y,0),Vector3(.009,.009,.26),Art.surface("steel_dark"))
			var halo := _falloff(car,mount+Vector3.RIGHT*.13,Vector2(1.02,1.02),Color("ffb955a0"))
			halo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			var lamp := SpotLight3D.new()
			car.add_child(lamp)
			lamp.position = mount+Vector3.RIGHT*.13
			lamp.rotation = Vector3(-.26,-PI*.5,0)
			lamp.light_color = Color("ffd996")
			lamp.spot_range = 5.
			lamp.spot_angle = 34.
			lamp.light_energy = 4.

	# Feathered light spill and contact shadow follow the display car in world space.
	func _falloff(car: Car, at: Vector3, extent: Vector2, color: Color) -> Sprite3D:
		var texture := GradientTexture2D.new()
		texture.width = 128
		texture.height = 128
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(.5,.5)
		texture.fill_to = Vector2(1.,.5)
		texture.gradient = Gradient.new()
		texture.gradient.offsets = PackedFloat32Array([0.,.5,1.])
		texture.gradient.colors = PackedColorArray([color,Color(color,color.a*.68),Color(color,0.)])
		var sprite := Sprite3D.new()
		sprite.texture = texture
		sprite.position = at
		sprite.pixel_size = 1./128.
		sprite.scale = Vector3(extent.x,extent.y,1.)
		sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		car.add_child(sprite)
		return sprite


const ConsoleArt = preload("res://scripts/ui/title_panel.gd")
var camera := Camera3D.new()
var choices := VBoxContainer.new()
var prompt := VBoxContainer.new()
var pending := false
var resume: Button
var new_run: Button
var elapsed := 0.

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Prop.clear()
	Sfx.tension = 0
	add_child(Bay.new())
	add_child(camera)
	camera.fov = 54
	_process(0)
	var layer := CanvasLayer.new()
	add_child(layer)
	var shade := ColorRect.new()
	layer.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.material = ShaderMaterial.new()
	shade.material.shader = preload("res://scripts/ui/title.gdshader")
	var panel := ConsoleArt.new()
	layer.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.position = (shade.size-Vector2(854,480))*.5 + Vector2(33,34)
	for menu in [choices,prompt]:
		panel.add_child(menu)
		menu.position = Vector2(30,194)
		menu.add_theme_constant_override("separation",6)
	var saved = JSON.parse_string(FileAccess.get_file_as_string(GameState.SAVE_PATH)) if GameState.has_save() else null
	var active: bool = saved is Dictionary and not saved.get("flags",{}).get("entered",false)
	resume = _button(choices,"CONTINUE",_start.bind(false),"DAY %02d" % int(saved.get("day",1)) if active else "  —  —")
	resume.disabled = not active
	new_run = _button(choices,"NEW GAME",_confirm if active else _start.bind(true))
	_button(choices,"QUIT",get_tree().quit)
	var question := Label.new()
	question.text = "Replace your current save?"
	question.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	question.custom_minimum_size.y = 48
	question.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	question.add_theme_color_override("font_color",ConsoleArt.PAINT)
	prompt.add_child(question)
	_button(prompt,"KEEP SAVE",_cancel)
	_button(prompt,"START OVER",_start.bind(true))
	prompt.hide()
	(resume if active else new_run).grab_focus()
	var music := AudioStreamPlayer.new()
	add_child(music)
	music.stream = preload("res://assets/score/DeadRelay.ogg")
	music.volume_db = -6. + linear_to_db(Sfx.get_volume(&"Music"))
	music.tree_exiting.connect(music.stop)
	# Avoid a live looping stream during forced headless test shutdown.
	if DisplayServer.get_name() != "headless":
		music.play()


func _button(menu: VBoxContainer, caption: String, action: Callable, counter := "") -> Button:
	var b := ConsoleArt.Selector.new()
	for state in ["normal","focus","hover","pressed","hover_pressed","disabled"]:
		b.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	b.stamp = ConsoleArt.face(.95,.95,0.,1)
	b.small = ConsoleArt.face(.7,.95)
	menu.add_child(b)
	b.text = caption
	b.counter = counter
	b.custom_minimum_size = Vector2(240,48)
	b.mouse_entered.connect(func():
		if not b.disabled:
			b.grab_focus())
	b.focus_entered.connect(func():
		if elapsed > .1:
			Sfx.play_2d(&"ui_click",-12.,.8))
	b.button_down.connect(func(): Sfx.play_2d(&"clock_punch",-10.,1.15))
	b.pressed.connect(action)
	return b


func _confirm() -> void:
	choices.hide()
	prompt.show()
	prompt.get_child(1).grab_focus()


func _cancel() -> void:
	prompt.hide()
	choices.show()
	new_run.grab_focus()


func _start(fresh: bool) -> void:
	if pending:
		return
	pending = true
	if fresh:
		GameState.delete_save()
	GameState.reset()
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _process(delta: float) -> void:
	elapsed += delta
	camera.position = Vector3(3.32+.18*sin(elapsed*.16),1.1,2.2)
	camera.look_at(Vector3(-2.75,1.25,-2.34))


func _unhandled_input(event: InputEvent) -> void:
	if Playtest.visible:
		return
	if prompt.visible and event.is_action_pressed(&"ui_cancel"):
		_cancel()
		get_viewport().set_input_as_handled()
