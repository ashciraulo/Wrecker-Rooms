extends RefCounted
## Enamel control panels shared by the parts counter and pause menu.
const INK := Color("181912")
const GOLD := Color("edab3e")
const PAPER := Color("f0e7ce")
const STEEL := Color("414337")

static func box(fill: Color, edge: Color, margin := 4) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = edge
	s.border_width_bottom = 2
	s.set_content_margin_all(margin)
	return s


static func mount(panel: PanelContainer, wear: Texture2D) -> void:
	var t := Theme.new()
	t.default_font_size = 12
	var shell := box(Color("21221bfc"), Color("758077"), 12)
	shell.set_border_width_all(2)
	shell.shadow_size = 8
	shell.shadow_color = Color(0,0,0,.65)
	t.set_stylebox("panel", "PanelContainer", shell)
	for state: String in ["normal","hover","pressed","hover_pressed","disabled"]:
		var active := state.contains("pressed")
		var hover := state == "hover"
		var fill := GOLD if active else Color("585b48") if hover else Color("2b2c24") if state == "disabled" else STEEL
		var edge := Color("b26c24") if active else GOLD if hover else INK
		t.set_stylebox(state, "Button", box(fill,edge))
		var key := "font_color" if state == "normal" else "font_" + state + "_color"
		t.set_color(key,"Button",INK if active else Color("9ca59e") if state == "disabled" else PAPER)
	var focus := box(Color.TRANSPARENT,GOLD,0)
	focus.set_border_width_all(1)
	t.set_stylebox("focus","Button",focus)
	t.set_stylebox("scroll","VScrollBar",box(INK,INK,5))
	for state: String in ["grabber","grabber_highlight","grabber_pressed"]:
		t.set_stylebox(state,"VScrollBar",box(Color("778980") if state == "grabber" else GOLD,INK,4))
	var track := box(INK, STEEL, 2)
	t.set_stylebox("slider","HSlider",track)
	for state: String in ["grabber_area","grabber_area_highlight"]:
		t.set_stylebox(state,"HSlider",box(GOLD,INK,2))
	panel.theme = t
	# A Sprite leaves the container's minimum size and mouse hit areas alone.
	var skin := Sprite2D.new()
	skin.centered = false
	skin.texture = wear
	skin.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	skin.z_index = 1
	panel.add_child(skin)


static func plate(parent: Control, title: String) -> Label:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel",box(GOLD,Color("955422"),5))
	parent.add_child(bar)
	var line := HBoxContainer.new()
	bar.add_child(line)
	var stripe := Control.new()
	stripe.custom_minimum_size.x = 48
	line.add_child(stripe)
	stripe.draw.connect(func():
		for i in 5:
			var x := 4 + i * 8
			stripe.draw_line(Vector2(x,stripe.size.y-2),Vector2(x+7,2),INK,4))
	var face := FontVariation.new()
	face.base_font = ThemeDB.fallback_font
	face.variation_embolden = 0.7
	for caption in [title,""]:
		var l := Label.new()
		l.text = caption
		l.add_theme_font_override("font",face)
		l.add_theme_font_size_override("font_size",16)
		l.add_theme_color_override("font_color",INK)
		line.add_child(l)
		if caption.is_empty():
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			return l
	return null


static func selected(button: Button, role: String) -> void:
	var color: Color = {"Courier":GOLD,"Heavy":Color("a9bd78"),"Wreck":Color("e58454")}[role]
	button.add_theme_stylebox_override("disabled",box(color,color.darkened(.35)))
	button.add_theme_color_override("font_disabled_color",INK)
	button.text = "●  " + role
