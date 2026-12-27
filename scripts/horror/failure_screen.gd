class_name FailureScreen
extends CanvasLayer
## The "shift lost" card. Cuts to black, then types out what happened and what it costs:
## everything since the last clock-out, and a day. GameState reloads the save behind it.

const RED := Color(0.85, 0.16, 0.1)
const PAPER := Color(0.92, 0.9, 0.82)
const DIM := Color(0.6, 0.58, 0.52)

const REASONS := {
	"radio": "The radio went quiet, and you let it.",
	"overtime": "You didn't clock out.",
	"wash": "You stayed in the lane.",
}
const PROP_LINES := [
	"We'll say no more about it. Same time tomorrow.",
	"Let's call that one a training day. Unpaid, of course.",
	"Don't worry. I've kept your spot warm.",
	"Mistakes happen. I remember all of them.",
]

## Set by the director just before failing. Falls back to REASONS.
var reason_text := ""
var is_showing := false
var black: ColorRect
var title: Label
var reason: Label
var cost: Label
var prop_line: Label
var caption_label: Label
var _caption_fade: Tween


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	black = ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	black.modulate.a = 0.0
	add_child(black)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 40
	box.offset_right = -40
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	black.add_child(box)
	title = _label(box, "", 30, RED)
	reason = _label(box, "", 14, PAPER)
	cost = _label(box, "", 11, DIM)
	prop_line = _label(box, "", 12, Color(1.0, 0.82, 0.4))
	caption_label = Label.new()
	caption_label.add_theme_font_size_override("font_size", 12)
	caption_label.add_theme_color_override("font_color", Color(0.95, 0.75, 0.6))
	caption_label.add_theme_color_override("font_outline_color", Color.BLACK)
	caption_label.add_theme_constant_override("outline_size", 4)
	caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	caption_label.offset_left = -240
	caption_label.offset_right = 240
	caption_label.offset_top = 60
	caption_label.modulate.a = 0.0
	add_child(caption_label)
	visible = false


## A short italic-style caption near the top of the screen, for sounds that matter.
func caption(text: String, seconds := 3.0) -> void:
	visible = true
	caption_label.text = "[ %s ]" % text
	if _caption_fade and _caption_fade.is_valid():
		_caption_fade.kill()
	var tw := caption_label.create_tween()
	_caption_fade = tw
	tw.tween_property(caption_label, "modulate:a", 1.0, 0.2)
	tw.tween_interval(seconds)
	tw.tween_property(caption_label, "modulate:a", 0.0, 0.6)
	tw.tween_callback(func(): if not is_showing: visible = false)


func _label(parent: Node, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.visible_ratio = 0.0
	parent.add_child(l)
	return l


func show_failure(day: int, why: String) -> void:
	if is_showing:
		return
	is_showing = true
	visible = true
	title.text = "DAY %d  -  SHIFT LOST" % day
	reason.text = reason_text if reason_text != "" else REASONS.get(why, "Something went wrong on the floor.")
	cost.text = "Everything since you last clocked out is gone. Day %d starts now." % (day + 1)
	prop_line.text = "PROP:  \"%s\"" % PROP_LINES[(day + why.length()) % PROP_LINES.size()]
	Prop.clear()
	var tw := create_tween()
	tw.tween_property(black, "modulate:a", 1.0, 0.35)
	tw.tween_interval(0.6)
	for l in [title, reason, cost, prop_line]:
		tw.tween_property(l, "visible_ratio", 1.0, 0.03 * l.text.length()).from(0.0)
		tw.tween_interval(0.35)
