extends Node

var checks := 0
var failures := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",label)


func _ready() -> void:
	run.call_deferred()


func run() -> void:
	GameState.reset()
	GameState.autosave_enabled = false
	GameState.day = 3
	Prop.muted = true
	var ws := Workshop.new()
	ws.use_save = false
	add_child(ws)
	await get_tree().physics_frame
	var area := ws.get_area(&"assembly") as Assembly
	var roots := get_tree().get_nodes_in_group(&"roots")
	check(roots.size()==8,"eight sites")
	check(not ws.has_node("Auditor") and not ws.get_node("Horror").has_method("_audit"),"no visitor")
	var hud := ws.hud
	hud._refresh_growths()
	check(not hud.growth_button.visible, "hidden before discovery")
	GameState.quota_index = 1
	GameState.quota_set_completed.emit(0)
	for key in GameState.FLEET_KEYS:
		GameState.owned[key] = 1
	var player := ws.player
	for knot in roots:
		# Stand in front of the actual mounted growth and use the player's interaction ray.
		player.global_position = knot.global_position + knot.global_basis.z * 1.65
		player.global_position.y = knot.get_parent().global_position.y + .05
		player.velocity = Vector3.ZERO
		ws.sync_areas()
		await get_tree().create_timer(.25).timeout
		player.camera.look_at(knot.global_position)
		player._update_target()
		check(player.is_on_floor() and knot.organ.is_visible_in_tree(), knot.area + " visible from floor")
		check(player.get_target() == knot, knot.area + " targetable")
		hud._refresh_growths()
		check(not hud.growth_rows[knot.area].disabled, knot.area + " hint available")
		Input.action_press(&"interact")
		player._interact()
		player._update_hold(1.01)
		Input.action_release(&"interact")
		check(RootKnot.cut(knot.area) and not knot.pulse.visible, knot.area + " severed")
		hud._refresh_growths()
		check(hud.growth_rows[knot.area].disabled, knot.area + " marked complete")
	check(GameState.get_stat(&"roots_cut") == 8 and area.finale.all_roots_cut(), "all eight counted")
	GameState.flags.erase("root.workshop")
	check(not area.finale.all_roots_cut(), "partial progress")
	GameState.flags["clue.workshop"] = true
	hud._refresh_growths()
	check(area.finale.all_roots_cut() and hud.growth_button.text.ends_with("8 / 8"), "legacy progress")
	check(not area.source.visible,"hidden before reveal")
	# Check the actual live players synchronously before the first chime ends.
	Prop.clear()
	Prop.muted = false
	var before := int(Sfx._live.get(&"pa_chime",0))
	var screen := area.finale.screen
	screen.stage(ws,area,Vector3(0,2,3),Vector3(0,1,0),["One","Two","Three"])
	check(Sfx._live.get(&"pa_chime",0) == before+1,"first line opens the PA")
	screen._next_beat()
	screen._next_beat()
	check(Sfx._live.get(&"pa_chime",0) == before+1,"one chime across three lines")
	check(screen._caption.text == "Three" and ws.hud.subtitle_panel.get_script() == screen._caption.get_script(),"same caption component")
	screen._next_beat()
	await get_tree().create_timer(1.5).timeout
	check(not get_tree().paused and not ws.hud.subtitle_panel.visible,"no duplicate caption on return")
	ws.queue_free()
	await get_tree().create_timer(4.5).timeout
	print(checks," checks, ",failures," failed")
	get_tree().quit(int(failures>0))
