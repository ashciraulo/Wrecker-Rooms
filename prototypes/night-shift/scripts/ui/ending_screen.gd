class_name EndingScreen
extends CanvasLayer
## The endings' title cards and credits.
##
## play_over(): credits roll up the screen over the game while you keep working
##   (Employee of the Month).
## play_full(): fades to a colour, types the ending's lines, rolls the credits, then waits
##   for a key and hands the game back (Clock Out, Hostile Takeover).

signal finished

const CREDITS := [
	"WRECKER ROOMS",
	"",
	"Creative direction, design, playtesting",
	"Ash",
	"",
	"Built with Claude",
	"Engine: Godot 4.8 (MIT licence)",
	"Sounds: CC0 recordings, see CREDITS.md",
	"",
	"Voice of the Proprietor",
	"The Proprietor",
	"",
	"In memory of everyone on the line",
	"R.",
	"",
	"",
	"Thank you for your hard work.",
]
const SCROLL_SPEED := 22.0

var is_showing := false
var _bg: ColorRect
var _title: Label
var _lines: Label
var _credits: Label
var _hint: Label
var _waiting := false
var _scroll := false
var _over := false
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


## Credits drift up over the game. Nothing stops; the shift goes on.
func play_over(title: String) -> void:
	is_showing = true
	_over = true
	visible = true
	_bg.color = Color(0, 0, 0, 0)
	_title.text = ""
	_lines.text = ""
	_credits.text = title + "\n\n" + "\n".join(CREDITS)
	_credits.add_theme_color_override("font_color", Color(0.95, 0.9, 0.75, 0.85))
	_start_credits()


## A full ending: fade to `color`, type the title and lines, roll credits, wait for a key.
func play_full(title: String, lines: Array, color: Color, text_color: Color) -> void:
	is_showing = true
	_over = false
	visible = true
	_title.text = title
	_title.add_theme_color_override("font_color", text_color)
	_lines.text = "\n\n".join(lines)
	_lines.add_theme_color_override("font_color", text_color.darkened(0.15))
	_credits.text = "\n".join(CREDITS)
	_credits.add_theme_color_override("font_color", text_color)
	var tw := create_tween()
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


func _process(delta: float) -> void:
	if not _scroll:
		return
	_credits.position.y -= SCROLL_SPEED * delta
	if _credits.position.y + _credits.size.y < -10.0:
		_scroll = false
		_credits.visible = false
		if _over:
			_close()
		else:
			_waiting = true
			_hint.visible = true


## Skips straight to the end of the credits (tests, and impatient players on a full ending).
func skip() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_bg.color.a = 1.0 if not _over else 0.0
	if true:
		_scroll = false
		_credits.visible = false
		if _over:
			_close()
		else:
			_waiting = true
			_hint.visible = true


func _unhandled_input(event: InputEvent) -> void:
	if not is_showing or _over:
		return
	if event.is_action_pressed(&"interact") or event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		if _waiting:
			_close()
		elif _scroll:
			skip()


func _close() -> void:
	_waiting = false
	_hint.visible = false
	is_showing = false
	var tw := create_tween()
	tw.tween_property(_bg, "color:a", 0.0, 1.2)
	tw.parallel().tween_property(_title, "modulate:a", 0.0, 0.5)
	tw.parallel().tween_property(_lines, "modulate:a", 0.0, 0.5)
	tw.tween_callback(func():
		visible = false
		_title.modulate.a = 1.0
		_lines.modulate.a = 1.0
		finished.emit())
