extends Node
## Headless audio checks. Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_audio_tests.tscn
## Uses the Dummy audio driver in CI, so it checks wiring, not what things sound like.

var failures := 0
var checks := 0
var current := ""


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Prop.muted = true
	for t in [&"test_manifest_loads", &"test_code_uses_real_ids", &"test_buses", &"test_variants_rotate",
			&"test_instance_cap", &"test_volume_settings", &"test_babble", &"test_quota_jingle_replaces_chime",
			&"test_workshop_ambience", &"test_recorded_line_lookup"]:
		current = t
		GameState.reset()
		await call(t)
	print("\n%d audio checks, %d failed" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL [%s] %s" % [current, msg])


func test_manifest_loads() -> void:
	check(Sfx.sounds.size() >= 40, "manifest lists the rendered sounds (got %d)" % Sfx.sounds.size())
	for id in Sfx.sounds.keys():
		var list: Array = Sfx.sounds[id]
		check(not list.is_empty(), "%s has at least one variant" % id)
		for s in list:
			check(s is AudioStream and s.get_length() > 0.02, "%s variant has audio" % id)
	for id in [&"amb_room_tone", &"amb_fluoro", &"amb_wind_doors", &"hold_music_1"]:
		var s := Sfx.loop_stream(id)
		check(s is AudioStreamOggVorbis and s.loop, "%s loops" % id)
		check(not (Sfx.sounds[id][0] as AudioStreamOggVorbis).loop, "%s loop copy leaves the original alone" % id)


## Every Sfx call in the game names a sound that exists, so nothing goes silent after a rename.
func test_code_uses_real_ids() -> void:
	var re := RegEx.create_from_string("Sfx\\.(?:play_2d|play_3d|make_loop_2d|make_loop_3d|stream)\\(&\"([a-z0-9_]+)\"")
	var found := 0
	for path in _scripts("res://scripts"):
		var text := FileAccess.get_file_as_string(path)
		for m in re.search_all(text):
			found += 1
			check(Sfx.has_sound(StringName(m.get_string(1))), "%s uses a real sound: %s" % [path.get_file(), m.get_string(1)])
	check(found > 20, "found the game's sound calls (%d)" % found)
	for id in WorkshopRadio.TRACKS:
		check(Sfx.has_sound(id), "radio track %s exists" % id)


func _scripts(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(d)))
	return out


func test_buses() -> void:
	for bus in Sfx.BUSES:
		check(AudioServer.get_bus_index(bus) > 0, "bus %s exists" % bus)
	check(AudioServer.get_bus_effect_count(AudioServer.get_bus_index(&"Voice")) >= 3, "Voice bus has the PA chain")
	check(AudioServer.get_bus_effect_count(AudioServer.get_bus_index(&"Music")) >= 3, "Music bus has the radio chain")
	check(Sfx.default_bus[&"pa_chime"] == &"Voice", "PA sounds route to Voice")
	check(Sfx.default_bus[&"clang"] == &"SFX", "world sounds route to SFX")
	var p := Sfx.play_2d(&"prop_syllable")
	check(p != null and p.bus == &"Voice", "2D voice sounds use the Voice bus")
	var q := Sfx.play_2d(&"ui_click")
	check(q != null and q.bus == &"UI", "2D effects use the UI bus")
	var r := Sfx.play_3d(&"clunk", Vector3.ZERO)
	check(r != null and r.bus == &"SFX", "3D effects use the SFX bus")
	for n in [p, q, r]:
		if n:
			n.queue_free()
	await get_tree().process_frame


func test_variants_rotate() -> void:
	var prev: AudioStream = null
	var repeats := 0
	for i in 40:
		var s := Sfx.stream(&"step")
		if s == prev:
			repeats += 1
		prev = s
	check(repeats == 0, "the same footstep never plays twice in a row")
	check(Sfx.stream(&"creak") != null and Sfx.stream(&"tick") != null, "old ids still resolve")
	check(Sfx.stream(&"no_such_sound") == null, "unknown ids return null")


func test_instance_cap() -> void:
	var made := 0
	for i in Sfx.MAX_INSTANCES + 4:
		if Sfx.play_3d(&"ratchet_click", Vector3.ZERO) != null:
			made += 1
	check(made == Sfx.MAX_INSTANCES, "one sound can't stack more than %d copies (got %d)" % [Sfx.MAX_INSTANCES, made])
	for c in Sfx._host().get_children():
		if c is AudioStreamPlayer3D:
			c.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	check(Sfx.play_3d(&"ratchet_click", Vector3.ZERO) != null, "the cap frees up when copies finish")


func test_volume_settings() -> void:
	var before := Sfx.get_volume(&"Music")
	Sfx.set_volume(&"Music", 0.5, false)
	var idx := AudioServer.get_bus_index(&"Music")
	check(is_equal_approx(Sfx.get_volume(&"Music"), 0.5), "volume reads back")
	check(absf(AudioServer.get_bus_volume_db(idx) - linear_to_db(0.5)) < 8.0, "bus volume follows the slider")
	Sfx.set_volume(&"Music", 0.0, false)
	check(AudioServer.is_bus_mute(idx), "zero mutes the bus")
	Sfx.set_volume(&"Music", before, false)
	var panel := AudioSettings.new()
	add_child(panel)
	check(panel.get_child_count() == AudioSettings.ROWS.size() + 1, "settings panel has a slider per bus and the murmur switch")
	panel.queue_free()


func test_babble() -> void:
	var VoiceScript = load("res://scripts/audio/prop_voice.gd")
	var s: Array = VoiceScript.build_babble("Morning! You must be the new hire. Welcome to the workshop.", 1.0, 10.0)
	check(s.size() >= 10 and s.size() <= 25, "a line gets a sensible number of syllables (%d)" % s.size())
	check(s[0][0] >= 1.0, "babble waits for the chime")
	var ordered := true
	for i in range(1, s.size()):
		ordered = ordered and s[i][0] > s[i - 1][0]
	check(ordered, "syllables are in order")
	var tight: Array = VoiceScript.build_babble("A very long line that would never fit in the time it has been given to say it.", 0.0, 1.5)
	check(tight[-1][0] <= 1.5, "babble speeds up to fit the subtitle (%.2f)" % tight[-1][0])
	check(VoiceScript.build_babble("[End of the Workshop prototype.]", 0.0, 5.0).is_empty(), "stage directions aren't spoken")
	var q: Array = VoiceScript.build_babble("Everything okay over there?", 0.0, 10.0)
	check(q[-1][1] > q[q.size() / 2][1], "questions rise at the end")


func test_quota_jingle_replaces_chime() -> void:
	GameState.quota_set_completed.emit(0)
	check(Sfx.play_2d(&"pa_chime") == null, "the chime is skipped right after the quota jingle")
	await get_tree().create_timer(0.6).timeout
	var p := Sfx.play_2d(&"pa_chime")
	check(p != null, "the chime plays again afterwards")
	if p:
		p.queue_free()


func test_workshop_ambience() -> void:
	var ws = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await get_tree().process_frame
	var amb: WorkshopAmbience = ws.get_node_or_null(^"Ambience")
	check(amb != null, "the Workshop has its ambience")
	if amb:
		var buzzes := amb.get_children().filter(func(c): return c is AudioStreamPlayer3D and c.stream and c.stream.resource_path == "" and c.bus == &"Ambience" and c.unit_size < 2.0)
		check(buzzes.size() == 6, "a buzz at each of the 6 ceiling lights (got %d)" % buzzes.size())
		check(amb.room_tone.playing, "room tone plays")
		check(amb.radio.music.playing and amb.radio.current_track in WorkshopRadio.TRACKS, "the radio is on")
		check(amb.radio.music.bus == &"Music", "the radio uses the Music bus")
		check(not amb.drone.playing, "no dread in the calm Workshop")
		for i in 12:
			check(Sfx.has_sound(amb.play_distant_event()), "distant events are real sounds")
		amb.radio.warp = 1.0
		await get_tree().process_frame
		check(amb.radio.music.pitch_scale < 0.9, "warp slows the radio")
		Sfx.tension = 1.0
		await get_tree().create_timer(2.0).timeout
		check(amb.drone.playing, "tension brings in the drone")
		Sfx.tension = 0.0
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await get_tree().process_frame


func test_recorded_line_lookup() -> void:
	var v = Sfx.get_node(^"PropVoice")
	check(v._line_keys.get("Lefty loosey! You're a natural.", "") == "first_bolt_1", "lines map to event_n file names")
	check(v.recorded_line("Lefty loosey! You're a natural.") == null, "no recordings yet, so it murmurs")
