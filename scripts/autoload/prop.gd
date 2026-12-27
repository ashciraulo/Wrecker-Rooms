extends Node
## One queue feeds both the HUD and the PA voice.

signal line_started(text: String, duration: float)
signal queue_finished

## Only events with workshop dialogue can start an announcement.
const DIALOGUE_PATHS := ["res://data/dialogue/prop_workshop.json"]

var lines: Dictionary = {}
var muted := false
## While held, lines wait in the queue. Empty event arrays deliberately stay silent.
var held := false
var shopping := false
var _queue: Array[String] = []
var _current := ""
var _timer := 0.0
var _speaking := false

func _ready() -> void:
	for path in DIALOGUE_PATHS:
		var f := FileAccess.open(path, FileAccess.READ)
		lines.merge(JSON.parse_string(f.get_as_text()), true)


## Plays the lines for an event. once=true skips events Prop has already said this run.
func event(name: String, once: bool = true) -> bool:
	if not lines.has(name) or lines[name].is_empty():
		return false
	var key := "said." + name
	if once and GameState.flags.get(key, false):
		return false
	GameState.flags[key] = true
	for l in lines[name]:
		say(l)
	return true


# Repeated signals use the physical alarm. Only the first occurrence can speak.
func event_random(name: String) -> bool:
	return not is_speaking() and event(name)


func say(text: String) -> void:
	if muted or text.strip_edges().is_empty():
		return
	_queue.append(text)
	if not _speaking and not held:
		_next()


## True while Prop is talking, or has lines waiting for the catalogue to close.
func is_speaking() -> bool:
	return _speaking or (held and not _queue.is_empty())


## Holds Prop's lines (on) or lets them play again (off). A line cut off by the hold is said
## again from the start afterwards, since the player never got to read it.
func hold(on: bool) -> void:
	if on == held:
		return
	held = on
	if on:
		if _speaking:
			_queue.push_front(_current)
			_speaking = false
			_timer = 0.0
			queue_finished.emit()
	elif not _queue.is_empty() and not _speaking and not muted:
		_next()


func line_duration(text: String) -> float:
	return 1.6 + 0.055 * text.length()


func skip() -> void:
	_timer = 0.0


func clear() -> void:
	if _speaking:
		queue_finished.emit()
	_queue.clear()
	_current = ""
	held = false
	_speaking = false
	_timer = 0.0


func _next() -> void:
	if _queue.is_empty():
		_speaking = false
		queue_finished.emit()
		return
	_speaking = true
	var text: String = _queue.pop_front()
	_current = text
	_timer = line_duration(text)
	line_started.emit(text, _timer)


func _process(delta: float) -> void:
	if _speaking:
		_timer -= delta
		if _timer <= 0.0:
			_next()
