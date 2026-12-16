extends SceneTree
## Headless pacing simulator for the Workshop. Plays the economy with a scripted "average player"
## and prints when each purchase and quota set lands. Run:
##   godot --headless -s res://tools/pacing_sim.gd
## Tune the player model below, or the prices in data/, then re-run.

# --- Player model (seconds) ---
const AIM_PER_BOLT := 0.5        # finding and aiming at the next bolt
const AIM_PER_PART := 1.5        # walking around the car to the next part
const WALK_TO_CHUTE := 10.0      # metres from an average bay to the Chute
const RUN_SPEED := 6.0           # metres per second, empty-handed
const PICKUP_DEPOSIT := 1.5      # picking up and feeding the Chute, per trip
const SHOP_TRIP := 8.0           # walking to the catalogue and buying
const BUY_ORDER := [&"dual_spanners", &"engine_hoist", &"ratchet"]
const MAX_MINUTES := 120.0

var gs: Node
var t := 0.0
var log_lines: PackedStringArray = []


func _initialize() -> void:
	# Autoloads finish _ready after this, so run on the first frame.
	_run.call_deferred()


func _run() -> void:
	gs = root.get_node("GameState")
	root.get_node("Prop").muted = true
	gs.reset()
	var car: CarDef = load("res://data/cars/hatchback.tres")
	print("Car: %s, %d parts, %d bolts, $%d total" % [car.display_name, car.parts.size(), car.total_bolts(), car.total_value()])
	var done_sets := 0
	var cars := 0
	while t < MAX_MINUTES * 60.0 and not gs.all_quotas_done():
		_strip_car(car)
		cars += 1
		while gs.quota_index > done_sets:
			done_sets += 1
			_log("Quota set %d done (car %d)" % [done_sets, cars])
	_log("Finished: %d cars stripped, $%d earned, quotas %s" % [cars, gs.get_stat(&"earned"), "all done" if gs.all_quotas_done() else "NOT done"])
	print("\n".join(log_lines))
	quit()


func _log(msg: String) -> void:
	log_lines.append("%6s  %s" % ["%d:%02d" % [int(t) / 60, int(t) % 60], msg])


func _strip_car(car: CarDef) -> void:
	var removed := {}
	var carry: Array[PartDef] = []
	var remaining := car.parts.duplicate()
	while not remaining.is_empty():
		var progress := false
		for p in remaining.duplicate():
			var ready := true
			for r in p.requires:
				if not removed.has(StringName(r)):
					ready = false
			if not ready:
				continue
			if p.needs_upgrade != &"" and not gs.owns(p.needs_upgrade):
				remaining.erase(p)  # left in the car and lost to the crusher
				progress = true
				continue
			var tool: ToolDef = gs.get_tool()
			var passes := ceili(float(p.bolts.size()) / tool.bolts_at_once)
			t += AIM_PER_PART + passes * (gs.bolt_time(tool) + AIM_PER_BOLT)
			removed[p.id] = true
			remaining.erase(p)
			gs.bump_stat(&"bolts", p.bolts.size())
			gs.bump_stat(StringName("removed." + p.category))
			carry.append(p)
			progress = true
			if _slots(carry) >= 2:
				_deliver(carry)
		if not progress:
			push_error("Car has an unremovable part order")
			return
	_deliver(carry)
	t += AIM_PER_PART
	gs.add_cash(car.shell_value)
	gs.bump_stat(&"crushed")
	_shop()


func _slots(carry: Array[PartDef]) -> int:
	var n := 0
	for p in carry:
		n += p.hand_slots()
	return n


func _deliver(carry: Array[PartDef]) -> void:
	if carry.is_empty():
		return
	var speed := RUN_SPEED
	for p in carry:
		if p.weight == PartDef.Weight.HEAVY:
			speed = minf(speed, RUN_SPEED * 0.45)
		elif p.weight == PartDef.Weight.MEDIUM:
			speed = minf(speed, RUN_SPEED * 0.85)
	t += WALK_TO_CHUTE / speed + WALK_TO_CHUTE / RUN_SPEED + PICKUP_DEPOSIT
	for p in carry:
		gs.add_cash(p.value)
		gs.bump_stat(StringName("delivered." + p.category))
	carry.clear()
	_shop()


func _shop() -> void:
	for id in BUY_ORDER:
		if gs.can_buy(id):
			t += SHOP_TRIP
			gs.buy(id)
			_log("Bought %s" % gs.get_item(id).display_name)
