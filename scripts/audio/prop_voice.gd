extends Node
## Prop's voice on the PA.
##
## Until Ash records the lines, each text line gets a murmur: short synthesized syllables,
## one per few letters, with a sentence-shaped pitch contour, played through the Voice
## bus so it sounds like a man talking through a ceiling horn. Subtitles carry the words.
##
## Recorded lines take over automatically: put them at
##   res://assets/audio/voice/lines/<event>_<n>.ogg   (or .wav)
## where <event> is the key in data/dialogue/*.json and <n> counts that event's lines
## from 1. For example, intro_1.ogg replaces the opening murmur.

const LINES_DIR := "res://assets/audio/voice/lines/"
const SYLLABLE_GAP := 0.135
const WORD_GAP := 0.05
const COMMA_PAUSE := 0.2
const STOP_PAUSE := 0.38
const FIRST_LINE_DELAY := 1.05

var _line_keys: Dictionary = {}  # text -> "event_n"
var _schedule: Array = []        # [time, pitch, volume_db]
var _clock := 0.0
var _pa_open := false
var _player: AudioStreamPlayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_index_lines.call_deferred()


func _index_lines() -> void:
	if not has_node(^"/root/Prop"):
		return
	for event in Prop.lines.keys():
		var list = Prop.lines[event]
		if list is Array:
			for i in list.size():
				_line_keys[String(list[i])] = "%s_%d" % [event, i + 1]
	Prop.line_started.connect(_on_line_started)
	Prop.queue_finished.connect(_on_queue_finished)


func recorded_line(text: String) -> AudioStream:
	var key: String = _line_keys.get(text, "")
	if key == "":
		return null
	for ext in [".ogg", ".wav"]:
		var path: String = LINES_DIR + key + ext
		if ResourceLoader.exists(path):
			return load(path)
	return null


func _on_line_started(text: String, duration: float) -> void:
	_schedule.clear()
	_clock = 0.0
	if _player and is_instance_valid(_player):
		_player.stop()
		_player.queue_free()
	var rec := recorded_line(text)
	var delay := 0.0 if _pa_open else FIRST_LINE_DELAY
	if not rec:
		if not Sfx.prop_babble:
			return
		_schedule = build_babble(text, delay, maxf(duration - delay - 0.3, 0.6))
		if _schedule.is_empty():
			return
	if not _pa_open:
		_pa_open = true
		Sfx.play_2d(&"pa_on", -10.0)
		Sfx.play_2d(&"pa_chime", -8.0)
	if rec:
		_player = AudioStreamPlayer.new()
		_player.stream = rec
		_player.bus = &"Voice"
		add_child(_player)
		_player.finished.connect(_player.queue_free)
		var playback := _player
		get_tree().create_timer(delay, true).timeout.connect(func():
			if is_instance_valid(playback) and playback == _player:
				playback.play())


func _on_queue_finished() -> void:
	if is_instance_valid(_player):
		_player.queue_free()
		_player = null
	if _pa_open:
		_pa_open = false
		_schedule.clear()
		Sfx.play_2d(&"pa_off", -12.0)


func _process(delta: float) -> void:
	if _schedule.is_empty():
		return
	_clock += delta
	while not _schedule.is_empty() and _schedule[0][0] <= _clock:
		var s: Array = _schedule.pop_front()
		# The PA slows down as more of the same body is exposed.
		var depth := clampf(float(GameState.quota_index)/maxi(1,GameState.quota_sets.size()-1),0,1)
		if GameState.flags.get("assembly.revealed",false):
			depth = 1.0
		Sfx.play_2d(&"prop_syllable", s[2], s[1] * (1.0-.38*depth))


## Turns a line of text into syllable times, pitches and volumes. Static so tests can call it.
## Stage directions in [brackets] are not spoken.
static func build_babble(text: String, start: float, max_length: float) -> Array:
	var out: Array = []
	var clean := text
	var re := RegEx.create_from_string("\\[[^\\]]*\\]")
	clean = re.sub(clean, "", true).strip_edges()
	if clean == "":
		return out
	var words := clean.split(" ", false)
	var t := 0.0
	var total_syl := 0
	for w in words:
		total_syl += _syllables(w)
	var n := 0
	var question := clean.ends_with("?")
	var exclaim := clean.ends_with("!")
	for w in words:
		var count := _syllables(w)
		for k in count:
			var progress := float(n) / maxf(total_syl - 1, 1)
			# Friendly salesman contour: starts up, drifts down, lifts for ? and !.
			var pitch := 1.06 - 0.12 * progress + randf_range(-0.05, 0.05)
			if k == 0:
				pitch += 0.04
			if progress > 0.8 and question:
				pitch += 0.2 * (progress - 0.8) / 0.2
			if exclaim:
				pitch += 0.06
			var vol := -6.0 + (0.0 if k == 0 else -2.5) + randf_range(-1.5, 0.5)
			out.append([t, pitch, vol])
			t += SYLLABLE_GAP * randf_range(0.85, 1.15)
			n += 1
		t += WORD_GAP
		var last := w.right(1)
		if last in [",", ";", ":"]:
			t += COMMA_PAUSE
		elif last in [".", "!", "?"]:
			t += STOP_PAUSE
	# Speak faster rather than run past the subtitle.
	var scale := minf(1.0, max_length / maxf(t, 0.01))
	for s in out:
		s[0] = start + s[0] * scale
	return out


static func _syllables(word: String) -> int:
	var letters := 0
	for c in word:
		if c.to_lower() != c.to_upper():
			letters += 1
	if letters == 0:
		return 0
	return clampi(roundi(letters / 3.2), 1, 4)
