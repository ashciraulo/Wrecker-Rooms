class_name TunnelScore
extends CanvasLayer
## The closing music and credits, over the walk through the tunnel. It belongs to the root rather
## than to a workshop, so it carries on without a break while one workshop replaces the other.

## How much of the walk the credits take up.
const SPAN := Vector2(.1, .9)
const FADE := .22

var progress := 0.
var _cards: Array[String] = []
var _label := Label.new()
var _music := AudioStreamPlayer.new()
var _drone: AudioStreamPlayer
var _leaving := false


func _init() -> void:
	name = "TunnelScore"
	layer = 3
	for block in "\n".join(EndingScreen.CREDITS).split("\n\n", false):
		if block.strip_edges() != "":
			_cards.append(block.strip_edges())


func _ready() -> void:
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.offset_bottom = -46
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", 14)
	_label.add_theme_color_override("font_color", Color("f6dbb9"))
	_label.add_theme_color_override("font_outline_color", Color(.05, 0, .01, .85))
	_label.add_theme_constant_override("outline_size", 5)
	_label.modulate.a = 0.
	add_child(_label)
	_drone = Sfx.make_loop_2d(&"amb_tension_drone", -13.)
	add_child(_drone)
	add_child(_music)
	_music.stream = preload("res://assets/score/BeyondTheTeeth.ogg")
	_music.volume_db = -40.
	create_tween().tween_property(_music, "volume_db", -6. + linear_to_db(Sfx.get_volume(&"Music")), 2.5)
	if DisplayServer.get_name() != "headless":
		_drone.play()
		_music.play()


func _process(_delta: float) -> void:
	if _leaving:
		return
	# Cards follow the distance walked, so standing still never skips one.
	var t := inverse_lerp(SPAN.x, SPAN.y, progress) * _cards.size()
	var i := floori(t)
	if t < 0. or i >= _cards.size():
		_label.modulate.a = 0.
		return
	_label.text = _cards[i]
	_label.modulate.a = smoothstep(0., FADE, t - i) * smoothstep(1., 1. - FADE, t - i)


func leave() -> void:
	if _leaving:
		return
	_leaving = true
	var tw := create_tween().set_parallel()
	tw.tween_property(_music, "volume_db", -60., 6.)
	tw.tween_property(_drone, "volume_db", -60., 3.)
	tw.tween_property(_label, "modulate:a", 0., .8)
	tw.chain().tween_callback(queue_free)
