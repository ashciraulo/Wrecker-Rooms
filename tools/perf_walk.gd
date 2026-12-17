extends Node
## Walks the player through every hallway (Workshop -> area -> Workshop) with rendering on,
## and prints per-hallway frame stats: worst frame, frames over 33 ms, average draw calls and
## objects drawn. For finding hitches in the hallways. Needs a display:
##   xvfb-run godot --rendering-driver opengl3 --audio-driver Dummy res://tools/perf_walk.tscn [-- id=wash_bay] [warm]
## `warm` runs the load-time shader warm-up first (as the real game does).
## Numbers from a software renderer are only good for before/after comparisons.

var only := ""
var warm := false
var ws: Workshop
var _samples: Array = []
var _last_us := 0
var _recording := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("id="):
			only = arg.substr(3)
		elif arg == "warm":
			warm = true
	Prop.muted = true
	_run.call_deferred()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _recording and _last_us > 0 and (now - _last_us) > 250000 and ws and ws.player:
		print("PERF   slow frame %d ms at %s (%s, look %s>%s t=%.2f)" % [(now - _last_us) / 1000, ws.player.global_position.round(),
			ws.player_area(), ws.looks.from_id, ws.looks.to_id, ws.looks.t])
	if _recording and _last_us > 0:
		_samples.append({
			"ms": (now - _last_us) / 1000.0,
			"draws": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			"objects": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		})
	_last_us = now


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _report(label: String) -> void:
	var worst := 0.0
	var slow := 0
	var total := 0.0
	var draws := 0
	var objs := 0
	var max_draws := 0
	for s in _samples:
		worst = maxf(worst, s.ms)
		total += s.ms
		if s.ms > 33.0:
			slow += 1
		draws += s.draws
		objs += s.objects
		max_draws = maxi(max_draws, s.draws)
	var n := maxi(_samples.size(), 1)
	print("PERF %-12s frames=%4d avg=%6.1fms worst=%6.1fms over33=%3d draws_avg=%5d draws_max=%5d objects_avg=%5d" % [
		label, _samples.size(), total / n, worst, slow, draws / n, max_draws, objs / n])


func _run() -> void:
	ws = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	await _frames(30)
	if warm:
		var t0 := Time.get_ticks_msec()
		await ShaderWarmup.run(ws)
		print("PERF warm-up took %d ms" % (Time.get_ticks_msec() - t0))
		await _frames(10)
	var wh: WorkshopHorror = ws.get_node("Horror")
	wh.director.auto_scares = false
	var det := ws.find_child("Detours", true, false)
	if det:
		det.set("_last", INF)  # no detours while measuring
	# Settle in the Workshop.
	_samples.clear()
	_recording = true
	await _frames(60)
	_report("workshop")
	for id in ws.passages:
		if only != "" and String(id) != only:
			continue
		var p: Passage = ws.passages[id]
		_samples.clear()
		await TestWalk.through(get_tree(), ws, p, true)
		_report(String(id) + " in")
		_samples.clear()
		await _frames(30)
		_report(String(id) + " stay")
		_samples.clear()
		await TestWalk.through(get_tree(), ws, p, false)
		_report(String(id) + " out")
	_recording = false
	get_tree().quit()
