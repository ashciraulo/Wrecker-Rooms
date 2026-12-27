class_name AudioSettings
extends VBoxContainer
## Volume sliders for the pause menu, plus the switch for Prop's PA murmur.
## Settings are saved by Sfx to user://audio.cfg.

const ROWS := [[&"Master", "Volume"], [&"SFX", "Effects"], [&"Ambience", "Ambience"],
	[&"Music", "Radio"], [&"Voice", "Prop (PA)"]]
const PAPER := Color(0.92, 0.89, 0.8)


func _ready() -> void:
	add_theme_constant_override("separation", 2)
	for row in ROWS:
		var h := HBoxContainer.new()
		add_child(h)
		var l := Label.new()
		l.text = row[1]
		l.custom_minimum_size = Vector2(80, 0)
		l.add_theme_font_size_override("font_size", 11)
		l.add_theme_color_override("font_color", PAPER)
		h.add_child(l)
		var s := HSlider.new()
		s.name = String(row[0])
		s.min_value = 0.0
		s.max_value = 1.0
		s.step = 0.05
		s.value = Sfx.get_volume(row[0])
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var bus: StringName = row[0]
		s.value_changed.connect(func(x): Sfx.set_volume(bus, x))
		s.drag_ended.connect(func(_changed): if bus != &"Master": Sfx.play_2d(_preview_id(bus), -6.0, 1.0, bus))
		h.add_child(s)
	var babble := CheckBox.new()
	babble.text = "Prop murmurs while talking"
	babble.button_pressed = Sfx.prop_babble
	babble.add_theme_font_size_override("font_size", 11)
	babble.toggled.connect(Sfx.set_prop_babble)
	add_child(babble)


func _preview_id(bus: StringName) -> StringName:
	match bus:
		&"Voice": return &"prop_syllable"
		&"Music": return &"radio_skip"
		&"Ambience": return &"pipe_tick"
	return &"bolt_pop"
