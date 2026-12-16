class_name FitLabel3D
extends Label3D
## A Label3D that shrinks its text to stay inside a fixed width (a screen, a board, a sign).
## Set max_width in metres; the label keeps base_pixel_size unless the text would be wider.

var max_width := 1.0
var base_pixel_size := 0.01
var _fitted_text := ""


func _process(_delta: float) -> void:
	if text != _fitted_text:
		refit()


func refit() -> void:
	_fitted_text = text
	var f: Font = font if font else ThemeDB.fallback_font
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if w <= 0.0 or w * base_pixel_size <= max_width:
		pixel_size = base_pixel_size
	else:
		pixel_size = max_width / w
