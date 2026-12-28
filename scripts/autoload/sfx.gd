extends Node
## All of the game's audio plumbing: buses, sound lookup, one-shots and volume settings.
##
## Sounds are rendered by tools/audio/render_audio.py into assets/audio/, listed in
## assets/audio/manifest.json (id -> variant files). play_2d/play_3d pick a variant at
## random, never the same one twice in a row. To swap in a recording, overwrite the file.
##
## Buses (built in code so tests and the editor agree):
##   SFX       world sounds, with a little room reverb
##   Ambience  room tone, lights, wind, distant noises, the tension drone
##   Music     the radio: band-limited and a bit crunchy, like a cheap speaker
##   Growths   the takeover's wet noises, sent through Ambience. GrowthSounds sets its level
##   Voice     Prop's PA: telephone band, overdrive and a big hall
##   UI        menus and HUD
## Sightings bypass routine work and PA ducking but follow the Effects slider.

signal volumes_changed

const MANIFEST_PATH := "res://assets/audio/manifest.json"
const SETTINGS_PATH := "user://audio.cfg"
const BUSES: Array[StringName] = [&"SFX", &"Ambience", &"Music", &"Voice", &"UI", &"Sightings", &"Growths"]
## Most copies of one sound that can play at once; extra requests are dropped.
const MAX_INSTANCES := 6
## Older call sites use these names.
const ALIASES := {
	&"tick": &"ui_click", &"creak": &"spanner_turn", &"pop": &"bolt_pop",
	&"clink": &"bolt_clink", &"hum": &"amb_fluoro",
}
const DUCK_DB := -7.0
const FOCUS_DEPTH := {&"SFX": 9.0, &"Ambience": 8.0, &"Music": 10.0, &"Voice": 4.0, &"UI": 5.0}
var _focus := 0.0
var _hold := 0.0
var _valve_hold := 0.0

## id -> Array of AudioStream variants.
var sounds: Dictionary = {}
## Which bus each id plays on by default, from its folder.
var default_bus: Dictionary = {}
## 0 = calm, 1 = dread. Raises the tension drone. The scare director will drive this.
var tension := 0.0
## Plays a murmur under Prop's text lines until real recordings exist.
var prop_babble := true

var _volumes := {&"Master": 0.8, &"SFX": 1.0, &"Ambience": 1.0, &"Music": 0.8, &"Voice": 1.0, &"UI": 1.0}
var _last_variant: Dictionary = {}
var _live: Dictionary = {}
var _duck := 0.0
var _voice: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_buses()
	_load_manifest()
	_load_settings()
	_voice = preload("res://scripts/audio/prop_voice.gd").new()
	_voice.name = "PropVoice"
	add_child(_voice)
	GameState.quota_set_completed.connect(_on_quota_set_completed)


func _process(delta: float) -> void:
	var talking := has_node(^"/root/Prop") and Prop.is_speaking()
	_duck = move_toward(_duck, 1.0 if talking else 0.0, delta * (4.0 if talking else 1.0))
	var previous := _focus
	if not get_tree().paused:
		var target := 1.0 if _hold > 0 else (.55 if _valve_hold > 0 else 0.0)
		_valve_hold = maxf(0, _valve_hold - delta)
		_focus = move_toward(_focus, target, delta / (.055 if _hold > 0 else .85))
		_hold = maxf(0, _hold - delta)
	for bus in FOCUS_DEPTH:
		if previous != _focus or bus in [&"Music", &"Ambience"]:
			_apply_volume(bus, _offset(bus))


func _offset(bus: StringName) -> float:
	var pa := DUCK_DB * _duck if bus in [&"Music", &"Ambience"] else 0.0
	# Two competing requests for quiet never add together.
	return minf(pa, -_focus * float(FOCUS_DEPTH.get(bus,0)))


# Keep the room quieter between strikes without pulsing on every hit.
func focus_valve() -> void:
	if get_volume(&"SFX") > .001:
		_valve_hold = .2


func focus_sighting(seconds := 1.65) -> void:
	if get_volume(&"SFX") > .001:
		_hold = maxf(_hold, seconds)


func sighting(id: StringName, pos: Vector3, db: float, pitch: float, jitter: float) -> AudioStreamPlayer3D:
	# Keep direction and some distance falloff, even across the large halls.
	var p := play_3d(id, pos, db, pitch, jitter, &"Sightings")
	if p:
		p.unit_size = 10.0
		p.max_distance = 0.0
		p.max_db = -1.0
		p.attenuation_filter_db = -3.0
	return p


# Keep a distant strike audible. Increase its level and brightness as the
# listener approaches. A rear source also sounds duller than a front source.
func position_valve(p: AudioStreamPlayer3D, pos: Vector3, distance: float, facing: float) -> void:
	p.global_position = pos
	var far := clampf((distance - 1.0) / 38.0, 0, 1)
	var behind := clampf(-facing, 0, 1)
	p.volume_db = -1.0 - 15.0 * pow(far, .78) - 5.0 * behind
	p.attenuation_filter_cutoff_hz = lerpf(8200, 1550, far) * (1.0 - .48*behind)
	p.attenuation_filter_db = -9.0


func valve_knock(pos: Vector3, listener: Vector3, urgency: float) -> AudioStreamPlayer3D:
	var p := sighting(&"valve_knock", pos, -6, lerpf(1.0, 1.15, urgency), .008)
	if p:
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		p.panning_strength = 1.65
		position_valve(p, pos, pos.distance_to(listener), 1.0)
	return p


func gofer_sound(id: StringName, pos: Vector3, db: float, pitch: float, jitter := .08) -> void:
	# Six or more bots often act on the same frame. Reserve room for the player's tool.
	var trim := 6.0 if id == &"scrap_charge" else 3.0
	play_3d(id, pos, db - trim, pitch, jitter, &"SFX", &"fleet")


# --- Playing sounds --------------------------------------------------------------------

## Returns a random variant of a sound, or null if the id is unknown.
func stream(id: StringName) -> AudioStream:
	id = ALIASES.get(id, id)
	var list: Array = sounds.get(id, [])
	if list.is_empty():
		return null
	var i := 0
	if list.size() > 1:
		i = randi() % (list.size() - 1)
		if i >= _last_variant.get(id, -1):
			i += 1
	_last_variant[id] = i
	return list[i]


func has_sound(id: StringName) -> bool:
	return sounds.has(ALIASES.get(id, id))


func play_3d(id: StringName, pos: Vector3, volume_db: float = 0.0, pitch: float = 1.0, pitch_jitter: float = 0.08, bus: StringName = &"", group: StringName = &"") -> AudioStreamPlayer3D:
	var key := id
	if bus == &"Sightings":
		key = StringName("cue." + String(id))
	elif group == &"fleet":
		key = StringName("fleet." + String(id))
		if _live.get(key,0) >= 3:
			return null
	var s := _take(id, key)
	if s == null:
		return null
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = maxf(pitch * (1.0 + randf_range(-pitch_jitter, pitch_jitter)), 0.05)
	p.unit_size = 4.0
	p.max_distance = 40.0
	p.bus = bus if bus != &"" else default_bus.get(ALIASES.get(id, id), &"SFX")
	p.attenuation_filter_cutoff_hz = 9000.0
	p.attenuation_filter_db = -12.0
	_host().add_child(p)
	p.global_position = pos
	_track(key, p)
	p.play()
	return p


## A footstep that sounds like what is underfoot: concrete, growth, or some of each. The first
## veins are tacky. Later the whole foot sinks in. Never louder than a step on concrete: it is heard all day.
func footstep(pos: Vector3, volume_db: float, pitch := 1.0, pitch_jitter := 0.08) -> void:
	var wet := GrowthMap.wetness(pos)
	var depth := GrowthMap.depth(pos)
	play_3d(&"step", pos, volume_db - lerpf(4.0, 9.0, depth) * wet, pitch * (1.0 - 0.12 * wet), pitch_jitter)
	if wet > 0.08:
		play_3d(&"step_tacky" if depth < 0.35 else &"step_flesh", pos,
			volume_db + lerpf(-14.0, -6.0, wet) + lerpf(0.0, 1.5, depth), pitch * lerpf(1.08, 0.88, depth), pitch_jitter)


func play_2d(id: StringName, volume_db: float = 0.0, pitch: float = 1.0, bus: StringName = &"") -> AudioStreamPlayer:
	var s := _take(id)
	if s == null:
		return null
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = pitch
	var real: StringName = ALIASES.get(id, id)
	p.bus = bus if bus != &"" else (&"Voice" if default_bus.get(real) == &"Voice" else &"UI")
	if p.bus == &"Voice":
		p.process_mode = Node.PROCESS_MODE_ALWAYS
	_host().add_child(p)
	_track(id, p)
	p.play()
	return p


## A looping player for beds and emitters. The caller owns it.
func make_loop_3d(id: StringName, volume_db: float, unit_size: float, max_distance: float, bus: StringName = &"Ambience") -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = loop_stream(id)
	p.volume_db = volume_db
	p.unit_size = unit_size
	p.max_distance = max_distance
	p.bus = bus
	p.attenuation_filter_db = -10.0
	return p


func make_loop_2d(id: StringName, volume_db: float, bus: StringName = &"Ambience") -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = loop_stream(id)
	p.volume_db = volume_db
	p.bus = bus
	return p


func loop_stream(id: StringName) -> AudioStream:
	var s := stream(id)
	if s == null:
		return null
	s = s.duplicate()
	if s is AudioStreamOggVorbis:
		s.loop = true
	elif s is AudioStreamWAV:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_end = int(s.get_length() * s.mix_rate)
	return s


func _take(id: StringName, key: StringName = &"") -> AudioStream:
	if _live.get(id if key == &"" else key, 0) >= MAX_INSTANCES:
		return null
	return stream(id)


func _track(id: StringName, p: Node) -> void:
	_live[id] = _live.get(id, 0) + 1
	p.finished.connect(p.queue_free)
	p.tree_exited.connect(func(): _live[id] = maxi(_live.get(id, 1) - 1, 0))


func _host() -> Node:
	var scene := get_tree().current_scene
	return scene if scene else self


func _on_quota_set_completed(_index: int) -> void:
	# A mechanical stamp acknowledges the board. Only speech opens the PA.
	play_2d(&"clock_punch", -4.0, .79)


# --- Volume settings ------------------------------------------------------------------

## Linear volume 0..1 for Master or one of BUSES.
func get_volume(bus: StringName) -> float:
	return _volumes.get(&"SFX" if bus == &"Sightings" else bus, 1.0)


func set_volume(bus: StringName, value: float, save := true) -> void:
	if bus == &"Sightings":
		bus = &"SFX"
	_volumes[bus] = clampf(value, 0.0, 1.0)
	_apply_volume(bus, _offset(bus))
	if bus == &"SFX":
		_apply_volume(&"Sightings", 0.0)
	if save:
		_save_settings()
	volumes_changed.emit()


func set_prop_babble(on: bool) -> void:
	prop_babble = on
	_save_settings()


func _apply_volume(bus: StringName, offset_db: float) -> void:
	var idx := AudioServer.get_bus_index(bus)
	if idx < 0:
		return
	var v: float = get_volume(bus)
	AudioServer.set_bus_mute(idx, v <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(v, 0.001)) + offset_db)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		for bus in _volumes.keys():
			_volumes[bus] = float(cfg.get_value("volume", String(bus), _volumes[bus]))
		prop_babble = bool(cfg.get_value("voice", "prop_babble", true))
	for bus in _volumes.keys():
		_apply_volume(bus, 0.0)
	_apply_volume(&"Sightings", 0.0)


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	for bus in _volumes.keys():
		cfg.set_value("volume", String(bus), _volumes[bus])
	cfg.set_value("voice", "prop_babble", prop_babble)
	cfg.save(SETTINGS_PATH)


# --- Setup ----------------------------------------------------------------------------

func _load_manifest() -> void:
	var f := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if f == null:
		push_error("Sfx: missing %s. Run tools/audio/render_audio.py." % MANIFEST_PATH)
		return
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	for id in data.keys():
		var list: Array = []
		for path in data[id]:
			var s := load(path) as AudioStream
			if s:
				list.append(s)
		var key := StringName(id)
		sounds[key] = list
		var path0: String = data[id][0]
		if path0.contains("/voice/"):
			default_bus[key] = &"Voice"
		elif path0.contains("/amb/"):
			default_bus[key] = &"Ambience"
		elif path0.contains("/music/"):
			default_bus[key] = &"Music"
		else:
			default_bus[key] = &"SFX"


func _setup_buses() -> void:
	if AudioServer.get_bus_index(&"SFX") >= 0:
		return
	for bus in BUSES:
		AudioServer.add_bus()
		var idx := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus)
		AudioServer.set_bus_send(idx, &"Ambience" if bus == &"Growths" else &"Master")
	# The Workshop is a big, hard room: concrete, steel, a high roof.
	var room := AudioEffectReverb.new()
	room.room_size = 0.55
	room.damping = 0.55
	room.spread = 0.8
	room.hipass = 0.15
	room.dry = 1.0
	room.wet = 0.16
	_add_effect(&"SFX", room)
	var amb_room := room.duplicate()
	amb_room.wet = 0.1
	_add_effect(&"Ambience", amb_room)
	# Growths start out muffled. GrowthSounds opens this up.
	_add_effect(&"Growths", AudioEffectLowPassFilter.new())
	# The radio: a small cone speaker in a plastic box.
	var r_hp := AudioEffectHighPassFilter.new()
	r_hp.cutoff_hz = 220.0
	_add_effect(&"Music", r_hp)
	var r_lp := AudioEffectLowPassFilter.new()
	r_lp.cutoff_hz = 4200.0
	_add_effect(&"Music", r_lp)
	var r_dist := AudioEffectDistortion.new()
	r_dist.mode = AudioEffectDistortion.MODE_OVERDRIVE
	r_dist.drive = 0.18
	r_dist.post_gain = -2.0
	_add_effect(&"Music", r_dist)
	_add_effect(&"Music", room.duplicate())
	# Prop's PA: horn speakers up in the rafters.
	var v_hp := AudioEffectHighPassFilter.new()
	v_hp.cutoff_hz = 380.0
	_add_effect(&"Voice", v_hp)
	var v_lp := AudioEffectLowPassFilter.new()
	v_lp.cutoff_hz = 3400.0
	_add_effect(&"Voice", v_lp)
	var v_dist := AudioEffectDistortion.new()
	v_dist.mode = AudioEffectDistortion.MODE_OVERDRIVE
	v_dist.drive = 0.3
	v_dist.post_gain = -3.0
	_add_effect(&"Voice", v_dist)
	var hall := AudioEffectReverb.new()
	hall.room_size = 0.8
	hall.damping = 0.4
	hall.predelay_msec = 60.0
	hall.dry = 0.9
	hall.wet = 0.3
	_add_effect(&"Voice", hall)
	# Keep stacked crashes from clipping.
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -0.5
	_add_effect(&"Master", limiter)


func _add_effect(bus: StringName, fx: AudioEffect) -> void:
	AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), fx)


func _exit_tree() -> void:
	sounds.clear()
