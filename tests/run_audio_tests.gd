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
			&"test_instance_cap", &"test_volume_settings", &"test_mix", &"test_valve_range", &"test_babble", &"test_quota_and_speech",
			&"test_workshop_ambience", &"test_growths_under_the_radio", &"test_footsteps_follow_the_growths", &"test_the_tunnel_takes_over", &"test_the_songs_turn", &"test_recorded_line_lookup"]:
		current = t
		GameState.reset()
		await call(t)
	await get_tree().create_timer(2.0).timeout # Let the last voices drain before engine shutdown.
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
	var re := RegEx.create_from_string("Sfx\\.(?:play_2d|play_3d|gofer_sound|sighting|make_loop_2d|make_loop_3d|stream)\\(&\"([a-z0-9_]+)\"")
	var found := 0
	for path in _scripts("res://scripts"):
		var text := FileAccess.get_file_as_string(path)
		for m in re.search_all(text):
			found += 1
			check(Sfx.has_sound(StringName(m.get_string(1))), "%s uses a real sound: %s" % [path.get_file(), m.get_string(1)])
	check(found > 20, "found the game's sound calls (%d)" % found)
	for id in WorkshopRadio.TRACKS:
		check(Sfx.has_sound(id), "radio track %s exists" % id)
		for age in range(1, 5):
			check(Sfx.has_sound(StringName("%s_age%d" % [id, age])), "%s has version %d" % [id, age])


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


func test_quota_and_speech() -> void:
	Prop.clear()
	Prop.muted = false
	var chimes: int = Sfx._live.get(&"pa_chime",0)
	GameState.quota_set_completed.emit(1)
	Prop.event("quota_2_done")
	Prop.say("  ")
	check(Sfx._live.get(&"pa_chime",0) == chimes, "silent lots do not chime")
	Prop.say("There you are.")
	Prop.say("Second line.")
	var v = Sfx.get_node("PropVoice")
	check(Sfx._live.get(&"pa_chime",0) == chimes+1, "one chime per announcement")
	check(not v._schedule.is_empty() and v._schedule[-1][0] < Prop._timer, "short speech fits after a silent quota")
	Prop.clear()
	check(not v._pa_open and v._schedule.is_empty(),"clearing speech closes the PA")
	Prop.muted = true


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


func _workshop_at(stage: int) -> Workshop:
	GameState.quota_index = mini(stage * 2, 16)
	var ws: Workshop = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	GameState.quota_index = mini(stage * 2, 16) # a new game starts from the first lot
	var takeover := ws.get_node("Takeover")
	takeover._advance(-1)
	ws.get_node("Horror").director.auto_scares = false
	ws.player.set_physics_process(false)
	var map: GrowthMap
	for i in 600:
		await get_tree().process_frame
		map = ws.get_node("Ambience").growths.map
		if map and map.is_ready():
			break
	check(map != null and map.is_ready() and map.stage == stage, "the growth map catches up with stage %d" % stage)
	return ws


func _close(ws: Workshop) -> void:
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.remove_from_group(&"loose_parts")
	ws.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	GameState.reset()


func test_growths_under_the_radio() -> void:
	for i in 8:
		check(GrowthSounds.EXPOSED_DB[i + 1] >= GrowthSounds.EXPOSED_DB[i], "silence gives away more at stage %d" % (i + 1))
		check(GrowthSounds.COVERED_DB[i + 1] > GrowthSounds.COVERED_DB[i], "more gets past the music at stage %d" % (i + 1))
	for i in 9:
		check(GrowthSounds.COVERED_DB[i] < GrowthSounds.EXPOSED_DB[i], "the music hides something at stage %d" % i)
	var bus := AudioServer.get_bus_index(&"Growths")
	check(AudioServer.get_bus_send(bus) == &"Ambience", "growths follow the Ambience slider")
	for stage in [0, 8]:
		var ws := await _workshop_at(stage)
		var amb: WorkshopAmbience = ws.get_node("Ambience")
		var growths := amb.growths
		check(amb.radio.music.attenuation_model == AudioStreamPlayer3D.ATTENUATION_DISABLED and amb.radio.music.max_distance == 0.0,
			"the music is as loud in every corner")
		check(growths.wet.playing and growths.gut.playing, "the growths are always making noise")
		check(is_equal_approx(growths.level, stage), "a loaded game starts at its own stage's loudness")
		for i in 5:
			growths._process(1.0)
		var covered := AudioServer.get_bus_volume_db(bus)
		check(is_equal_approx(covered, GrowthSounds.COVERED_DB[stage]), "held down while the radio plays")
		amb.radio.power_off()
		for i in 5:
			growths._process(1.0)
		check(is_equal_approx(AudioServer.get_bus_volume_db(bus), GrowthSounds.EXPOSED_DB[stage]), "they come up when it stops")
		amb.radio.power_on()
		for i in 5:
			growths._process(1.0)
		check(is_equal_approx(AudioServer.get_bus_volume_db(bus), covered), "and the music covers them again")
		check(growths.map.spots.is_empty() == (stage == 0), "squelches come from the tissue once there is some")
		await _close(ws)


## Counts which step sounds a footstep adds.
func _step_ids(pos: Vector3) -> Array:
	var ids := [&"step", &"step_tacky", &"step_flesh"]
	var before := ids.map(func(id): return Sfx._live.get(id, 0))
	Sfx.footstep(pos, -14.0)
	var out := []
	for i in 3:
		if Sfx._live.get(ids[i], 0) > before[i]:
			out.append(ids[i])
	return out


func test_the_songs_turn() -> void:
	for i in 8:
		var now: int = WorkshopRadio.AGE[i]
		var next: int = WorkshopRadio.AGE[i + 1]
		check(next > now or (next == now and WorkshopRadio.DRAG[i + 1] > WorkshopRadio.DRAG[i]), "stage %d sounds worse than the one before" % (i + 1))
	var ws := await _workshop_at(6)
	var radio: WorkshopRadio = ws.get_node("Ambience").radio
	check(radio.stage == 6 and radio.music.stream == Sfx.stream(StringName("%s_age3" % radio.current_track)), "a loaded game plays its own stage's version")
	radio.set_stage(0)
	check(radio.music.stream == Sfx.stream(radio.current_track) and radio.warp == 0.0, "a clean workshop gets the original back")
	var song := radio.current_track
	radio.music.play(radio.music.stream.get_length() * 0.5)
	await get_tree().process_frame
	radio.set_stage(8, true)
	check(radio.current_track == song and radio.music.playing and radio.is_covering(), "the same song carries on when a stage arrives")
	check(radio.music.stream == Sfx.stream(StringName("%s_age4" % song)), "as the last version of itself")
	radio.power_off()
	radio.set_stage(4, true)
	check(not radio.music.playing, "a new stage never switches a dead radio on")
	radio.power_on()
	check(radio.music.stream == Sfx.stream(StringName("%s_age2" % radio.current_track)), "and it comes back at the new stage")
	await _close(ws)


func test_the_tunnel_takes_over() -> void:
	var ws := await _workshop_at(0)
	var amb: WorkshopAmbience = ws.get_node("Ambience")
	var takeover := ws.get_node("Takeover")
	takeover.set_physics_process(false)
	takeover._add_throat(true)
	var bus := AudioServer.get_bus_index(&"Growths")
	takeover.throat.along = 30.0
	amb.growths._process(0.1)
	amb.radio._process(0.1)
	check(amb.radio.music.volume_db < -60.0, "no radio deep in the tunnel")
	check(is_equal_approx(AudioServer.get_bus_volume_db(bus), GrowthSounds.EXPOSED_DB[8] + GrowthSounds.TUNNEL_DB), "the tunnel is loud whatever the stage")
	check(&"step_flesh" in _step_ids(Vector3(0, -2, -30)), "tunnel steps sink in, even on the way back to a clean workshop")
	takeover.throat.along = 0.0
	for i in 5:
		amb.growths._process(1.0)
	amb.radio._process(0.1)
	check(is_equal_approx(amb.radio.music.volume_db, WorkshopRadio.MUSIC_DB), "the radio is back in the room")
	check(is_equal_approx(AudioServer.get_bus_volume_db(bus), GrowthSounds.COVERED_DB[0]), "and the growths are hidden again")
	await get_tree().create_timer(0.9).timeout
	await _close(ws)


func test_footsteps_follow_the_growths() -> void:
	check(GrowthMap.wetness(Vector3.ZERO) == 0.0, "no workshop, no growths")
	var share := []
	for stage in [0, 3, 5, 8]:
		var ws := await _workshop_at(stage)
		var total := 0.0
		var wettest := Vector3.ZERO
		var driest := Vector3.ZERO
		for x in range(-9, 10):
			for z in range(-7, 8):
				var p := Vector3(x, 0, z)
				total += GrowthMap.wetness(p) / (19 * 15)
				if GrowthMap.wetness(p) > GrowthMap.wetness(wettest):
					wettest = p
				if GrowthMap.wetness(p) < GrowthMap.wetness(driest):
					driest = p
		share.append(total)
		if stage < 8:
			check(_step_ids(driest) == [&"step"], "bare concrete sounds like concrete at stage %d" % stage)
		if stage == 3:
			check(&"step_tacky" in _step_ids(wettest), "the first veins are tacky")
		elif stage > 3:
			check(&"step_flesh" in _step_ids(wettest), "the foot sinks in at stage %d" % stage)
		await get_tree().create_timer(0.9).timeout
		await _close(ws)
	print("floor under growths at stages 0, 3, 5, 8: ", share)
	check(share[0] == 0.0 and share[1] > 0.0 and share[2] > share[1] and share[3] > share[2] and share[3] > 0.6,
		"growths cover more of the floor as they take over")


func test_recorded_line_lookup() -> void:
	var v = Sfx.get_node(^"PropVoice")
	check(v._line_keys.get(Prop.lines["radio_rule_intro"][0], "") == "radio_rule_intro_1", "lines map to event_n file names")
	check(v.recorded_line(Prop.lines["radio_rule_intro"][0]) == null, "no recordings yet, so it murmurs")

func test_mix() -> void:
	var saved := Sfx.get_volume(&"SFX")
	var work := AudioServer.get_bus_index(&"SFX")
	var cue := AudioServer.get_bus_index(&"Sightings")
	Sfx.set_volume(&"SFX", 1, false)
	for i in 12:
		Sfx.gofer_sound(&"ratchet_click", Vector3.ZERO, -15, 1.25)
	check(Sfx._live[&"fleet.ratchet_click"] == 3, "simultaneous fleet clicks bounded")
	check(Sfx.play_3d(&"ratchet_click", Vector3.ZERO) != null, "fleet leaves player clicks available")
	for i in Sfx.MAX_INSTANCES:
		Sfx.play_3d(&"ratchet_click", Vector3.ZERO)
	var alert := Sfx.sighting(&"ratchet_click", Vector3.RIGHT*12, 2, .5, 0)
	check(alert != null and alert.bus == &"Sightings", "cue reserved even during saturated ratchets")
	Sfx.focus_sighting()
	Sfx._process(.06)
	check(is_equal_approx(AudioServer.get_bus_volume_db(work), -9.0), "work ducks for sighting")
	check(is_zero_approx(AudioServer.get_bus_volume_db(cue)), "cue stays clear")
	Sfx._duck = 1
	check(is_equal_approx(Sfx._offset(&"Ambience"), -8.0), "PA and encounter dips do not stack")
	Sfx.set_volume(&"SFX", .5, false)
	check(is_equal_approx(AudioServer.get_bus_volume_db(cue), linear_to_db(.5)), "cue follows effects slider")
	Sfx.focus_sighting(.1)
	Sfx._process(.2)
	check(Sfx._hold > 1, "shorter requests never truncate a cue")
	Sfx._process(2)
	Sfx._process(1)
	check(is_equal_approx(AudioServer.get_bus_volume_db(work), linear_to_db(.5)), "returns to new slider level")
	Sfx.set_volume(&"SFX", 0, false)
	Sfx.focus_sighting()
	check(AudioServer.is_bus_mute(cue) and Sfx._hold == 0, "muting effects silences sightings without ducking")
	Sfx.set_volume(&"SFX", saved, false)
	await get_tree().create_timer(.6).timeout

func test_valve_range() -> void:
	var near := Sfx.valve_knock(Vector3.LEFT*2, Vector3.ZERO, 0)
	var far := Sfx.valve_knock(Vector3.RIGHT*PressureRule.FAR, Vector3.ZERO, 0)
	var beyond := Sfx.valve_knock(Vector3.RIGHT*60, Vector3.ZERO, 1)
	check(far.bus == &"Sightings" and far.max_distance == 0.0, "pipe warning has no hard cutoff")
	check(far.attenuation_model == AudioStreamPlayer3D.ATTENUATION_DISABLED, "no double attenuation")
	check(near.volume_db - far.volume_db > 11 and far.volume_db >= -16, "distinct near and far levels")
	check(beyond.volume_db >= -16 and beyond.pitch_scale > far.pitch_scale, "urgent pipe carries beyond selection range")
	check(far.global_position.x == PressureRule.FAR and near.global_position.x == -2, "each knock comes from the valve")
	var front := far.volume_db
	Sfx.position_valve(far,far.global_position,PressureRule.FAR,-1)
	check(far.volume_db <= front - 4.9, "turning away muffles the pipe")
	await get_tree().create_timer(1).timeout
