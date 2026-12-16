extends Node
## Headless tests for the Assembly (area 5): the line, its rule, the arms, the endings.
## Exits with code 1 if anything fails. Run:
##   godot --headless res://tests/run_assembly_tests.tscn

var failures := 0
var checks := 0
var current := ""
var failed_reasons: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Prop.muted = true
	GameState.autosave_enabled = false
	GameState.shift_failed.connect(func(_d, r): failed_reasons.append(r))
	for t in [&"test_scripts_load", &"test_line_car_data", &"test_area_gating", &"test_line_rule_resolved",
			&"test_line_rule_fails", &"test_line_rule_waits_outside", &"test_endless_sets", &"test_automation_flag",
			&"test_speaker_box_strips"]:
		current = t
		GameState.reset()
		failed_reasons.clear()
		await call(t)
	print("\n%d assembly checks, %d failed" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL [%s] %s" % [current, msg])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


## Index of the first Assembly quota set.
func _first_assembly_set() -> int:
	for i in GameState.quota_sets.size():
		if GameState.quota_sets[i].get("area", "") == "assembly":
			return i
	return -1


# --- A stand-in line for the rule ---------------------------------------------------------

class FakeLine extends Node3D:
	signal car_shipped(car)
	var inside := true
	var rush := false

	func is_player_inside() -> bool:
		return inside

	func set_rush(on: bool) -> void:
		rush = on

	func crusher_point() -> Vector3:
		return Vector3(5, 0, 0)


func _rule_setup() -> Array:
	var director := HorrorDirector.new()
	director.auto_scares = false
	director.failure_hold = -1.0
	add_child(director)
	var line := FakeLine.new()
	add_child(line)
	var player := Node3D.new()
	add_child(player)
	var rule := LineRule.new()
	add_child(rule)
	rule.setup(line, player)
	await get_tree().process_frame
	return [director, line, player, rule]


func _rule_free(objs: Array) -> void:
	GameState.shift_active = false
	for o in objs:
		if is_instance_valid(o):
			o.queue_free()
	await get_tree().process_frame


# --- Tests -------------------------------------------------------------------------------

func test_scripts_load() -> void:
	for p in ["res://scripts/world/assembly.gd", "res://scripts/world/assembly_line.gd", "res://scripts/world/line_arm.gd",
			"res://scripts/world/finale.gd", "res://scripts/world/auditor_clue.gd", "res://scripts/ui/ending_screen.gd",
			"res://scripts/horror/line_rule.gd", "res://scripts/horror/assembly_horror.gd"]:
		var s: Script = load(p)
		check(s != null and s.can_instantiate(), "%s compiles" % p)


func test_line_car_data() -> void:
	for id in ["line_saloon", "line_ute"]:
		var d: CarDef = load("res://data/cars/%s.tres" % id)
		check(d != null and d.parts.size() >= 15, "%s has parts" % id)
		check(d.total_value() > 10000, "%s is worth more than a yard car ($%d)" % [id, d.total_value()])
		check(not d.body.is_empty(), "%s has a body for CarBody" % id)


func test_area_gating() -> void:
	var first := _first_assembly_set()
	check(first > 0, "assembly quota sets come after the others (first at %d)" % first)
	GameState.quota_index = first - 1
	var ids: Array = GameState.shop_items().map(func(i): return i.id)
	check(not &"assembly_key" in ids, "the key isn't for sale before the Assembly's sets")
	GameState.quota_index = first
	ids = GameState.shop_items().map(func(i): return i.id)
	check(&"assembly_key" in ids, "the key is for sale once the board reaches the Assembly")
	check(not &"line_arm" in ids, "arms need the key")
	GameState.owned[&"assembly_key"] = 1
	ids = GameState.shop_items().map(func(i): return i.id)
	check(&"line_arm" in ids and &"line_gofer" in ids, "arms and Line Gofers follow the key")


func test_line_rule_resolved() -> void:
	var o := await _rule_setup()
	var line: FakeLine = o[1]
	var rule: LineRule = o[3]
	GameState.start_shift()
	rule._inside_time = 100.0
	rule.schedule_in(0.05)
	await _wait(0.2)
	check(rule.active, "a rush starts when scheduled")
	check(line.rush, "the line shows the rush")
	check(rule.needed == 1, "the first rush needs one car")
	rule._process(rule.fill_time * 0.8)
	check(rule.klaxon_on, "the klaxon sounds past the red mark")
	line.car_shipped.emit(null)
	check(not rule.active, "shipping a car ends the first rush")
	check(not line.rush, "the line calms down")
	check(failed_reasons.is_empty(), "no failure")
	await _rule_free(o)


func test_line_rule_fails() -> void:
	var o := await _rule_setup()
	var rule: LineRule = o[3]
	GameState.flags["line_rule.seen"] = true
	GameState.stats[&"line_days"] = 4
	GameState.start_shift()
	rule._inside_time = 100.0
	rule.schedule_in(0.01)
	await _wait(0.1)
	check(rule.active and rule.needed == 2, "later rushes need two cars")
	o[1].car_shipped.emit(null)
	check(rule.active and rule.backlog == 0.0, "one car isn't enough, but it takes the meter down")
	rule._process(rule.fill_time + 1.0)
	await _wait(3.0)
	check(failed_reasons.has("line"), "a full backlog ends the shift (%s)" % [failed_reasons])
	await _rule_free(o)


func test_line_rule_waits_outside() -> void:
	var o := await _rule_setup()
	var line: FakeLine = o[1]
	var rule: LineRule = o[3]
	GameState.start_shift()
	rule._inside_time = 100.0
	rule.schedule_in(0.01)
	await _wait(0.1)
	line.inside = false
	rule._process(rule.fill_time * 2.0)
	check(rule.active and rule.backlog < 0.05, "the meter doesn't fill while you're in another area")
	check(failed_reasons.is_empty(), "no failure from another area")
	GameState.clock_out()
	check(not rule.active and not line.rush, "clocking out calls off the rush")
	await _rule_free(o)


func test_endless_sets() -> void:
	var fin := Finale.new()
	add_child(fin)
	await get_tree().process_frame
	var base := GameState.quota_sets.size()
	var fi := Finale.final_index()
	check(fi == base - 1, "the final set is the last one shipped")
	GameState.quota_index = fi
	check(Finale.at_final(), "at the final set")
	GameState.quota_index = fi + 1
	GameState.stats[&"line_shipped"] = 50
	fin.ensure_endless_sets()
	check(GameState.quota_sets.size() == base + 1, "an endless set appears after the final one")
	var q := GameState.current_quota()
	check(q.get("endless", false) and q.title == Finale.ENDLESS_TITLE, "it's an OBLIGATIONS set")
	check(int(q.tasks[0].target) > 50, "its targets are ahead of where you are")
	var saved: Array = GameState.flags.endless_sets.duplicate(true)
	# A reload rebuilds the same board.
	while GameState.quota_sets.size() > base:
		GameState.quota_sets.pop_back()
	fin.ensure_endless_sets()
	check(GameState.quota_sets.size() == base + 1 and int(GameState.current_quota().tasks[0].target) == int(saved[0][0]), "reload rebuilds the same endless set")
	while GameState.quota_sets.size() > base:
		GameState.quota_sets.pop_back()
	fin.queue_free()
	await get_tree().process_frame


func test_automation_flag() -> void:
	check(not Finale.automation_complete(), "nothing automated at the start")
	for u in GameState.upgrades:
		if u.automation:
			GameState.owned[u.id] = u.max_level
	check(Finale.automation_complete(), "every automation upgrade maxed counts as full automation")
	check(is_equal_approx(Finale.automation_fraction(), 1.0), "automation fraction reads 100%")
	var ids := []
	for u in GameState.upgrades:
		if u.automation:
			ids.append(u.id)
	check(&"gofer" in ids and &"line_arm" in ids and &"line_gofer" in ids, "Gofers and line arms count as automation (%s)" % [ids])


func test_speaker_box_strips() -> void:
	var d := Finale.speaker_box_def()
	var car := Car.new()
	add_child(car)
	car.build(d)
	check(car.parts.size() == d.parts.size(), "the speaker box builds")
	var guard := 0
	while not car.is_stripped() and guard < 20:
		guard += 1
		for id in car.parts.keys():
			var p: Part = car.parts.get(id)
			if p and p.blocked_by().is_empty():
				for b in p.remaining_bolts():
					b.work(1.0)
		await get_tree().physics_frame
	check(car.is_stripped(), "every part of the speaker box can come off")
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		p.queue_free()
	car.queue_free()
	await get_tree().process_frame
