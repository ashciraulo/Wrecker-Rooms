extends Node
## The Proprietor's PA voice. Text-only for now: queues subtitle lines for the HUD.

signal line_started(text: String, duration: float)
signal queue_finished

## Prop's lines, one file per area. Later files add events (and win on clashes).
const DIALOGUE_PATHS := ["res://data/dialogue/prop_workshop.json", "res://data/dialogue/prop_back_lot.json",
	"res://data/dialogue/prop_showroom.json",
	"res://data/dialogue/prop_wash_bay.json",
	"res://data/dialogue/prop_quarters.json",
	"res://data/dialogue/prop_undercroft.json",
	"res://data/dialogue/prop_pipeworks.json",
	"res://data/dialogue/prop_assembly.json",
	"res://data/dialogue/prop_backrooms.json"]

var lines: Dictionary = {}
var muted := false
var _queue: Array[String] = []
var _timer := 0.0
var _speaking := false


func _ready() -> void:
	for path in DIALOGUE_PATHS:
		var f := FileAccess.open(path, FileAccess.READ)
		lines.merge(JSON.parse_string(f.get_as_text()), true)


## Plays the lines for an event. once=true skips events Prop has already said this run.
func event(name: String, once: bool = true) -> bool:
	if not lines.has(name):
		return false
	var key := "said." + name
	if once and GameState.flags.get(key, false):
		return false
	GameState.flags[key] = true
	for l in lines[name]:
		say(l)
	return true


## Plays one random line for an event (for repeatable chatter like "idle").
func event_random(name: String) -> void:
	if lines.has(name) and not _speaking:
		say(lines[name].pick_random())


func say(text: String) -> void:
	if muted:
		return
	_queue.append(text)
	if not _speaking:
		Sfx.play_2d(&"pa_chime", -8.0)
		_next()


func is_speaking() -> bool:
	return _speaking


func line_duration(text: String) -> float:
	return 1.6 + 0.055 * text.length()


func skip() -> void:
	_timer = 0.0


func clear() -> void:
	_queue.clear()
	_speaking = false
	_timer = 0.0


func _next() -> void:
	if _queue.is_empty():
		_speaking = false
		queue_finished.emit()
		return
	_speaking = true
	var text: String = _queue.pop_front()
	_timer = line_duration(text)
	line_started.emit(text, _timer)


func _process(delta: float) -> void:
	if _speaking:
		_timer -= delta
		if _timer <= 0.0:
			_next()
