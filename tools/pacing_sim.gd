extends SceneTree
## Headless pacing simulator for the Workshop. Plays the economy with a scripted "average player"
## and prints when each purchase and quota set lands. Run:
##   godot --headless -s res://tools/pacing_sim.gd
## Tune the player model below, or the prices in data/, then re-run.
## It uses the real GameState (prices, shop unlocks, quotas), so balance changes show up here.

# --- Player model (seconds, metres) ---
const AIM_PER_BOLT := 0.5        # finding and aiming at the next bolt
const AIM_PER_PART := 1.5        # walking around the car to the next part
const WALK_TO_CHUTE := 10.0      # from an average bay to the Chute
const RUN_SPEED := 6.0           # empty-handed
const PICKUP_DEPOSIT := 1.5      # picking up and feeding the Chute, per trip
const SHOP_TRIP := 8.0           # walking to the catalogue and buying
const HOLD_TO_SCRAP := 1.0
## Buy greedily in this order whenever the shop offers it and there's cash.
## Shopping happens between shifts only. The sim buys in this priority order and saves
## up for the first thing it can't afford yet, rather than frittering cash on cheap items.
const BUY_ORDER := [&"dual_spanners", &"engine_hoist", &"ratchet", &"coffee", &"sack_trolley", &"gofer",
	&"longer_shifts", &"gofer", &"gofer_speed", &"coffee_strength", &"overdrive", &"longer_shifts",
	&"coffee_duration", &"gofer", &"gofer_speed", &"overdrive_strength", &"overdrive_duration"]
const CLOCK_TRIP := 12.0         # walking to the time clock and back to the cars
## Gofers: a round trip is out and back plus handling. The player leaves a part to the
## Gofers if one will be free within this many seconds, otherwise carries it.
const GOFER_TRIP_DISTANCE := 2.0 * 11.0
const GOFER_HANDLING := 1.0
const GOFER_WAIT := 25.0
const MAX_MINUTES := 150.0

var gs: Node
var t := 0.0
var log_lines: PackedStringArray = []
var gofer_free: Array[float] = []
var pending: Array = []  # [time, PartDef] deliveries by Gofers


func _initialize() -> void:
	# Autoloads finish _ready after this, so run on the first frame.
	_run.call_deferred()


func _run() -> void:
	gs = root.get_node("GameState")
	root.get_node("Prop").muted = true
	gs.reset()
	gs.autosave_enabled = false
	gs.start_shift()
	_use_powerups()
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
	_log("Finished on day %d: %d cars stripped, $%d earned, %d by Gofers, quotas %s" % [gs.day, cars, gs.get_stat(&"earned"),
		gs.get_stat(&"gofer_deliveries"), "all done" if gs.all_quotas_done() else "NOT done"])
	print("\n".join(log_lines))
	quit()


func _log(msg: String) -> void:
	log_lines.append("%6s  %s" % ["%d:%02d" % [int(t) / 60, int(t) % 60], msg])


func _advance(seconds: float) -> void:
	t += seconds
	gs.tick_shift(seconds)
	if gs.is_time_up():
		_end_shift()
	# Pay out Gofer deliveries that have landed.
	pending.sort_custom(func(a, b): return a[0] < b[0])
	while not pending.is_empty() and pending[0][0] <= t:
		var p: PartDef = pending.pop_front()[1]
		_pay(p)
		gs.bump_stat(&"gofer_deliveries")


func _pay(p: PartDef) -> void:
	gs.add_cash(p.value)
	gs.bump_stat(StringName("delivered." + p.category))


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
			_advance(AIM_PER_PART + passes * (gs.bolt_time(tool) + AIM_PER_BOLT))
			removed[p.id] = true
			remaining.erase(p)
			gs.bump_stat(&"bolts", p.bolts.size())
			gs.bump_stat(StringName("removed." + p.category))
			progress = true
			if not _hand_to_gofer(p):
				carry.append(p)
				if _slots(carry) >= gs.carry_slots():
					_deliver(carry)
		if not progress:
			push_error("Car has an unremovable part order")
			return
	_deliver(carry)
	_advance(AIM_PER_PART + HOLD_TO_SCRAP)
	gs.add_cash(car.shell_value)
	gs.bump_stat(&"crushed")


func _hand_to_gofer(p: PartDef) -> bool:
	if p.weight == PartDef.Weight.HEAVY or gofer_free.is_empty():
		return false
	var best := 0
	for i in gofer_free.size():
		if gofer_free[i] < gofer_free[best]:
			best = i
	if gofer_free[best] > t + GOFER_WAIT:
		return false
	var start := maxf(t, gofer_free[best])
	var speed: float = 2.2 * (1.0 + 0.3 * gs.level(&"gofer_speed")) * gs.powerup_multiplier(&"overdrive")
	gofer_free[best] = start + GOFER_TRIP_DISTANCE / speed + GOFER_HANDLING
	pending.append([gofer_free[best], p])
	return true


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
		elif p.weight == PartDef.Weight.MEDIUM and not gs.owns(&"sack_trolley"):
			speed = minf(speed, RUN_SPEED * 0.85)
	_advance(WALK_TO_CHUTE / speed + WALK_TO_CHUTE / RUN_SPEED + PICKUP_DEPOSIT)
	for p in carry:
		_pay(p)
	carry.clear()


## Walk to the clock, clock out, shop, clock back in, use powerups.
func _end_shift() -> void:
	t += CLOCK_TRIP
	gs.clock_out()
	_shop()
	gs.start_shift()
	_use_powerups()


func _use_powerups() -> void:
	for pw in gs.powerups:
		gs.use_powerup(pw.id)


func _shop() -> void:
	var offered: Array = gs.shop_items().map(func(i): return i.id)
	for id in BUY_ORDER:
		if id in offered and not gs.is_maxed(id) and not gs.can_buy(id):
			break  # save up for this one
		if id in offered and gs.can_buy(id):
			var price: int = gs.price_of(id)
			gs.buy(id)
			var lv: int = gs.level(id)
			_log("Bought %s%s for $%d" % [gs.get_item(id).display_name, " %d" % lv if gs.max_level(id) > 1 else "", price])
			if id == &"gofer":
				gofer_free.append(t)
			offered = gs.shop_items().map(func(i): return i.id)
	t += SHOP_TRIP
