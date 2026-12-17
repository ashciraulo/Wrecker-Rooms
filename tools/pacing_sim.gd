extends SceneTree
## Headless pacing simulator for the Workshop and the Back Lot. Plays the economy with a scripted "average player"
## and prints when each purchase and quota set lands. Run:
##   godot --headless -s res://tools/pacing_sim.gd
## Tune the player model below, or the prices in data/, then re-run.
## It uses the real GameState (prices, shop unlocks, quotas), so balance changes show up here.

# --- Player model (seconds, metres) ---
const AIM_PER_BOLT := 0.5        # finding and aiming at the next bolt
const AIM_PER_PART := 1.5        # walking around the car to the next part
const WALK_TO_CHUTE := 10.0      # from an average bay to the Chute
const YARD_WALK_TO_CHUTE := 32.0 # yard bay (both just across from the office) to its doorway, the hallway, and on to the Workshop Chute
const YARD_ARRIVAL := 30.0       # first walk out to the Back Lot and a look round
const RUN_SPEED := 6.0           # empty-handed
const PICKUP_DEPOSIT := 1.5      # picking up and feeding the Chute, per trip
const SHOP_TRIP := 8.0           # walking to the catalogue and buying
const HOLD_TO_SCRAP := 1.0
## Buy greedily in this order whenever the shop offers it and there's cash.
## Shopping happens between shifts only. The sim buys in this priority order and saves
## up for the first thing it can't afford yet, rather than frittering cash on cheap items.
## Back Lot items are only offered once the Workshop is done; the key goes first then.
const BUY_ORDER := [&"dual_spanners", &"engine_hoist", &"ratchet", &"back_lot_key", &"dual_ratchets", &"sack_trolley",
	&"gofer", &"yard_gofer", &"yard_crane", &"flatbed_cart", &"yard_gofer", &"coffee", &"gofer", &"longer_shifts", &"gofer_speed",
	&"coffee_strength", &"overdrive", &"longer_shifts", &"coffee_duration", &"gofer", &"gofer_speed",
	&"overdrive_strength", &"overdrive_duration"]
## Back Lot cars, in the order the sim meets them (roughly the yard's 62/38 saloon/ute mix).
const YARD_CARS := [&"saloon", &"ute", &"saloon", &"saloon", &"ute", &"saloon", &"ute", &"saloon"]
const CLOCK_TRIP := 12.0         # walking to the time clock and back to the cars
const YARD_CLOCK_TRIP := 80.0    # from the yard: down the hallway to the Workshop's clock and back
## Gofers: a round trip is out and back plus handling. The player leaves a part to the
## Gofers if one will be free within this many seconds, otherwise carries it.
const GOFER_TRIP_DISTANCE := 2.0 * 11.0
const YARD_GOFER_TRIP_DISTANCE := 2.0 * 44.0  # Gofers park in the Workshop and walk the hallway
const GOFER_HANDLING := 1.0
const GOFER_WAIT := 25.0
const MAX_MINUTES := 300.0
## Areas this sim plays; it stops when the board moves past them (the Assembly has its own sim,
## tools/pacing_sim_assembly.gd).
const SIM_AREAS := ["workshop", "back_lot"]

var gs: Node
var t := 0.0
var log_lines: PackedStringArray = []
var gofer_free: Array[float] = []
var yard_gofer_free: Array[float] = []
var pending: Array = []  # [time, PartDef, in_yard] deliveries by Gofers
var in_yard := false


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
	var yard := {}
	for id in YARD_CARS:
		yard[id] = load("res://data/cars/%s.tres" % id)
	for c in [car] + yard.values():
		print("Car: %s, %d parts, %d bolts, $%d total" % [c.display_name, c.parts.size(), c.total_bolts(), c.total_value()])
	var done_sets := 0
	var cars := 0
	var yard_cars := 0
	var workshop_done_at := 0.0
	while t < MAX_MINUTES * 60.0 and _in_sim_areas():
		if not in_yard and gs.owns(&"back_lot_key"):
			in_yard = true
			_advance(YARD_ARRIVAL)
			_log("Into the Back Lot")
		if in_yard:
			_strip_car(yard[YARD_CARS[yard_cars % YARD_CARS.size()]])
			yard_cars += 1
		else:
			_strip_car(car)
		cars += 1
		while gs.quota_index > done_sets:
			done_sets += 1
			_log("Quota set %d done (car %d)" % [done_sets, cars])
			if done_sets == 5:
				workshop_done_at = t
	_log("Workshop sets took %d min; Back Lot sets took %d min (%d yard cars)" % [int(workshop_done_at / 60.0), int((t - workshop_done_at) / 60.0), yard_cars])
	_log("Finished on day %d: %d cars stripped, $%d earned, %d by Gofers, quotas %s" % [gs.day, cars, gs.get_stat(&"earned"),
		gs.get_stat(&"gofer_deliveries"), "all done" if not _in_sim_areas() else "NOT done"])
	_log("Cash at the end: $%d (the Showroom key is $%d)" % [gs.cash, gs.price_of(&"showroom_key")])
	print("\n".join(log_lines))
	quit()


func _in_sim_areas() -> bool:
	return not gs.all_quotas_done() and gs.current_area() in SIM_AREAS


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
		var job: Array = pending.pop_front()
		var p: PartDef = job[1]
		_pay(p, job[2])
		gs.bump_stat(&"gofer_deliveries")


func _pay(p: PartDef, yard: bool = in_yard) -> void:
	gs.add_cash(p.value)
	gs.bump_stat(StringName("delivered." + p.category))
	if yard:
		gs.bump_stat(&"yard_earned", p.value)
		gs.bump_stat(StringName("yard." + p.category))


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
	if in_yard:
		gs.bump_stat(&"yard_earned", car.shell_value)
		gs.bump_stat(&"yard_crushed")


func _hand_to_gofer(p: PartDef) -> bool:
	# One pool: every Gofer roams to wherever the player is working (Workshop.sync_gofers).
	var pool := gofer_free
	if p.weight == PartDef.Weight.HEAVY or pool.is_empty():
		return false
	var best := 0
	for i in pool.size():
		if pool[i] < pool[best]:
			best = i
	if pool[best] > t + GOFER_WAIT:
		return false
	var start := maxf(t, pool[best])
	var speed: float = 2.2 * (1.0 + 0.3 * gs.level(&"gofer_speed")) * gs.powerup_multiplier(&"overdrive")
	var trip: float = YARD_GOFER_TRIP_DISTANCE if in_yard else GOFER_TRIP_DISTANCE
	if gs.owns(&"gofer_warp"):
		trip *= 0.5  # the part warps to the Chute; the Gofer only walks out
	pool[best] = start + trip / speed + GOFER_HANDLING
	pending.append([pool[best], p, in_yard])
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
		elif p.weight == PartDef.Weight.MEDIUM and not gs.owns(&"sack_trolley") and not gs.owns(&"flatbed_cart"):
			speed = minf(speed, RUN_SPEED * 0.85)
	var walk := YARD_WALK_TO_CHUTE if in_yard else WALK_TO_CHUTE
	_advance(walk / speed + walk / RUN_SPEED + PICKUP_DEPOSIT)
	for p in carry:
		_pay(p)
	carry.clear()


## Walk to the clock, clock out, shop, clock back in, use powerups.
func _end_shift() -> void:
	t += YARD_CLOCK_TRIP if in_yard else CLOCK_TRIP
	gs.clock_out()
	_shop()
	gs.start_shift()
	_use_powerups()


func _use_powerups() -> void:
	for pw in gs.powerups:
		gs.use_powerup(pw.id)


func _shop() -> void:
	var offered: Array = gs.shop_items().map(func(i): return i.id)
	# What the board asks you to buy comes first (a player reads the board).
	var wanted: Array = []
	for task in gs.current_quota().get("tasks", []):
		var stat := String(task.stat)
		if stat.begins_with("owned.") and gs.get_stat(StringName(stat)) < gs.task_target(task):
			wanted.append(StringName(stat.substr(6)))
	for id in wanted + BUY_ORDER:
		if id in offered and not gs.is_maxed(id) and not gs.can_buy(id):
			break  # save up for this one
		if id in offered and gs.can_buy(id):
			var price: int = gs.price_of(id)
			gs.buy(id)
			var lv: int = gs.level(id)
			_log("Bought %s%s for $%d" % [gs.get_item(id).display_name, " %d" % lv if gs.max_level(id) > 1 else "", price])
			if id == &"gofer":
				gofer_free.append(t)
			elif id == &"yard_gofer":
				gofer_free.append(t)
			offered = gs.shop_items().map(func(i): return i.id)
	t += SHOP_TRIP
