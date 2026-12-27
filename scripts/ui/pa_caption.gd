extends Label
## Shared PA strip for the shop, shop floor and close-ups.
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_font_size_override("font_size",17)
	add_theme_color_override("font_color", Color("fff7eb"))
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	offset_left = 60
	offset_right = -60
	offset_top = -121
	offset_bottom = -41
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var ink := StyleBoxFlat.new()
	ink.bg_color = Color("0b0907ee")
	ink.border_width_top = 2
	ink.border_color = Color("c28a35")
	ink.content_margin_left = 22
	ink.content_margin_right = 22
	add_theme_stylebox_override("normal", ink)
	hide()
