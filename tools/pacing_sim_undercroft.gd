extends SceneTree
## Headless pacing simulator for the Undercroft (area 4). Starts the economy at the moment
## the player comes down the stairs, with what they'll own by the end of the Wash Bay (see
## ARRIVAL), and plays the Undercroft's quota sets with a scripted "average player":
##   godot --headless -s res://tools/pacing_sim_undercroft.gd
## It uses the real GameState (prices, shop unlocks, quotas, the payslip formula), so balance
## changes in data/ show up here. Target: 50 to 60 minutes for the five sets.
##
## What's modelled beyond the Back Lot sim: the torch (time in the dark drains it; trips to a
## lit pillar to charge, logged as breaks), section failures (some lit bays go dark for a
## while each shift), the payslip at clock-out, and Undercroft Gofers.

# --- What the player has on arrival (end of the Wash Bay) ---
const ARRIVAL := {"dual_ratchets": 1, "engine_hoist": 1, "flatbed_cart": 1, "longer_shifts": 4,
	"coffee": 1, "coffee_strength": 3, "coffee_duration": 3, "overdrive": 1, "overdrive_strength": 3,
	"overdrive_duration": 3, "gofer_speed": 3, "undercroft_key": 1, "gofer": 3, "yard_gofer": 4, "wash_gofer": 3,
	"gofer_warp": 1}
## Cash left after buying the key, from the end of the Staff Quarters (pacing_sim_area.gd).
const START_CASH := 350000
## The Wash Bay's tool at the end of it: the rattle gun (6x, chains to the next bolt).
const TOOL_SPEED := 6.0
const TOOL_BOLTS_AT_ONCE := 1
const AIM_PER_BOLT := 0.2        # chaining: barely any re-aiming within a part
const AIM_PER_PART := 1.6
const WALK_TO_CHUTE := 46.0      # average bay to the doorway, the hallway, and the Workshop Chute
const RUN_SPEED := 6.0
const PICKUP_DEPOSIT := 1.5
const SHOP_TRIP := 10.0
const HOLD_TO_SCRAP := 1.0
const CLOCK_TRIP := 90.0         # down the hallway to the Workshop's clock, and back
const ARRIVAL_LOOK := 40.0       # first walk round, Prop's intro
## Bays: 4 lit hub/A bays of 12 are lit, 6 dark (B and the Deep), 2 in A that fail now and
## then. Average share of a car's time spent in the dark, before section failures.
const DARK_SHARE := 0.55
## Seconds a section failure adds in the dark per shift, on average.
const FAILURE_DARK := 25.0
## A trip from a dark bay to a lit pillar and back, on top of the charging itself.
const CHARGE_WALK := 9.0
## Charge when the battery would run out within this many seconds.
const CHARGE_MARGIN := 12.0
const GOFER_TRIP_DISTANCE := 2.0 * 48.0  # from the Workshop, down the hallway (halved by gofer_warp)
const GOFER_HANDLING := 1.0
const GOFER_WAIT := 25.0
const MAX_MINUTES := 300.0
## Buy in this order (item, level), saving up for the next one rather than frittering cash.
const BUY_ORDER := [[&"torch_battery", 1], [&"under_gofer", 1], [&"lift_line", 1], [&"under_gofer", 2], [&"under_gofer", 3],
	[&"torch_battery", 2], [&"under_gofer", 4], [&"lift_line", 2], [&"torch_battery", 3]]
const CARS := [&"old_saloon", &"old_ute", &"old_saloon", &"old_ute", &"old_ute", &"old_saloon"]

var gs: Node
var t := 0.0
var log_lines: PackedStringArray = []
var gofer_free: Array[float] = []
var pending: Array = []
var battery := 0.0
var shift_breaks := 0.0
var shift_earned_start := 0
var shift_dark_left := 0.0
var docked := 0
## The game's own scripts, loaded once the autoloads exist (naming their classes at parse
## time would compile them before GameState is up).
var torch_script: Script
var area_script: Script


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	gs = root.get_node("GameState")
	root.get_node("Prop").muted = true
	torch_script = load("res://scripts/world/undercroft/torch.gd")
	area_script = load("res://scripts/world/undercroft/undercroft.gd")
	gs.reset()
	gs.autosave_enabled = false
	for id in ARRIVAL:
		gs.owned[StringName(id)] = ARRIVAL[id]
		gs.stats[StringName("owned." + id)] = ARRIVAL[id]
	gs.quota_index = _first_set()
	gs.equipped = &"dual_ratchets"
	gs.cash = START_CASH
	# Every Gofer the player owns roams to wherever they're working.
	for g in [&"gofer", &"yard_gofer", &"wash_gofer"]:
		for i in gs.level(g):
			gofer_free.append(0.0)
	battery = _capacity()
	var defs := {}
	for id in CARS:
		defs[id] = load("res://data/cars/%s.tres" % id)
	for c in defs.values():
		print("Car: %s, %d parts, %d bolts, $%d total" % [c.display_name, c.parts.size(), c.total_bolts(), c.total_value()])
	_start_shift()
	_advance(ARRIVAL_LOOK)
	var done := 0
	var cars := 0
	var first := _first_set()
	var earned_at_set := 0
	var set_start := 0.0
	var set_times: Array = []
	while t < MAX_MINUTES * 60.0 and gs.current_area() == "undercroft":
		_strip_car(defs[CARS[cars % CARS.size()]])
		cars += 1
		while gs.quota_index - first > done:
			done += 1
			set_times.append(t - set_start)
			set_start = t
			_log("Undercroft set %d done (car %d)" % [done, cars])
	var mins := t / 60.0
	var earned: int = gs.get_stat(&"under_earned")
	_log("Undercroft took %d min, day %d: %d cars, $%d earned below, $%d docked on payslips, quotas %s" % [int(mins), gs.day, cars,
		earned, docked, "all done" if gs.current_area() != "undercroft" else "NOT done"])
	var last := maxf(set_times[-1] if not set_times.is_empty() else 1.0, 1.0)
	print("\n".join(log_lines))
	print("Average car: $%d. Cash per minute over the area: $%d; in the last set: about $%d." % [
		(defs[&"old_saloon"].total_value() + defs[&"old_ute"].total_value()) / 2, int(earned / maxf(mins, 1.0)),
		int(_last_set_earned(first) / (last / 60.0))])
	print("Cash at the end: $%d (the Pipeworks key is $%d)" % [gs.cash, gs.price_of(&"pipeworks_key")])
	quit()


func _first_set() -> int:
	for i in gs.quota_sets.size():
		if gs.quota_sets[i].area == "undercroft":
			return i
	return 0


func _last_set_earned(first: int) -> int:
	var last_set: Dictionary = gs.quota_sets[first + 4]
	var prev: Dictionary = gs.quota_sets[first + 3]
	var a := 0
	var b := 0
	for task in last_set.tasks:
		if task.stat == "under_earned":
			a = gs.task_target(task)
	for task in prev.tasks:
		if task.stat == "under_earned":
			b = gs.task_target(task)
	return a - b


func _log(msg: String) -> void:
	log_lines.append("%6s  %s" % ["%d:%02d" % [int(t) / 60, int(t) % 60], msg])


func _capacity() -> float:
	return torch_script.BASE_CAPACITY + torch_script.PER_LEVEL * gs.level(&"torch_battery")


func _bolt_time() -> float:
	return gs.BASE_BOLT_TIME / TOOL_SPEED / gs.powerup_multiplier(&"coffee")


## Time passes. `dark` is the share of it spent in the dark (drains the torch).
func _advance(seconds: float, dark := 0.0) -> void:
	var drain := seconds * dark
	if shift_dark_left > 0.0 and dark > 0.0:
		var extra := minf(shift_dark_left, seconds * (1.0 - dark))
		shift_dark_left -= extra
		drain += extra
	battery -= drain
	if battery < CHARGE_MARGIN:
		var charge: float = (_capacity() - battery) / torch_script.CHARGE_RATE
		t += CHARGE_WALK + charge
		shift_breaks += charge
		gs.tick_shift(CHARGE_WALK + charge)
		battery = _capacity()
	t += seconds
	gs.tick_shift(seconds)
	if gs.is_time_up():
		_end_shift()
	pending.sort_custom(func(a, b): return a[0] < b[0])
	while not pending.is_empty() and pending[0][0] <= t:
		_pay(pending.pop_front()[1])
		gs.bump_stat(&"gofer_deliveries")


func _pay(p: PartDef) -> void:
	gs.add_cash(p.value)
	gs.bump_stat(&"under_earned", p.value)
	gs.bump_stat(StringName("under." + p.category))


func _strip_car(car: CarDef) -> void:
	var removed := {}
	var carry: Array[PartDef] = []
	var remaining := car.parts.duplicate()
	while not remaining.is_empty():
		for p in remaining.duplicate():
			if not Array(p.requires).all(func(r): return removed.has(StringName(r))):
				continue
			var passes := ceili(float(p.bolts.size()) / TOOL_BOLTS_AT_ONCE)
			_advance(AIM_PER_PART + passes * (_bolt_time() + AIM_PER_BOLT), DARK_SHARE)
			removed[p.id] = true
			remaining.erase(p)
			if not _hand_to_gofer(p):
				carry.append(p)
				if _slots(carry) >= gs.carry_slots():
					_deliver(carry)
	_deliver(carry)
	_advance(AIM_PER_PART + HOLD_TO_SCRAP, DARK_SHARE)
	gs.add_cash(car.shell_value)
	gs.bump_stat(&"under_earned", car.shell_value)
	gs.bump_stat(&"under_crushed")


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
	gofer_free[best] = start + GOFER_TRIP_DISTANCE * (0.5 if gs.owns(&"gofer_warp") else 1.0) / speed + GOFER_HANDLING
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
	_advance(WALK_TO_CHUTE / speed + WALK_TO_CHUTE / RUN_SPEED + PICKUP_DEPOSIT, DARK_SHARE * 0.4)
	for p in carry:
		_pay(p)
	carry.clear()


func _start_shift() -> void:
	gs.start_shift()
	shift_breaks = 0.0
	shift_earned_start = gs.get_stat(&"under_earned")
	shift_dark_left = FAILURE_DARK
	for pw in gs.powerups:
		gs.use_powerup(pw.id)


func _end_shift() -> void:
	t += CLOCK_TRIP
	gs.clock_out()
	# The payslip, by the game's own formula.
	var earned: int = gs.get_stat(&"under_earned") - shift_earned_start
	var amount: int = mini(int(round(shift_breaks * area_script.BREAK_RATE)), int(earned * area_script.PAYSLIP_CAP))
	gs.add_cash(-amount)
	docked += amount
	_shop()
	battery = _capacity()
	_start_shift()


func _shop() -> void:
	var offered: Array = gs.shop_items().map(func(i): return i.id)
	for entry in BUY_ORDER:
		var id: StringName = entry[0]
		if not id in offered or gs.level(id) >= entry[1]:
			continue
		if not gs.can_buy(id):
			break
		var price: int = gs.price_of(id)
		gs.buy(id)
		_log("Bought %s %d for $%d" % [gs.get_item(id).display_name, gs.level(id), price])
		if id == &"under_gofer":
			gofer_free.append(t)
		offered = gs.shop_items().map(func(i): return i.id)
	t += SHOP_TRIP
