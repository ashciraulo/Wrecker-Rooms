extends SceneTree
## Headless pacing simulator for the Wash Bay (area 3). Starts the moment the board reaches
## the Wash Bay's first set, with the kit a player has at the end of the Back Lot, and plays
## the hall second by second: nine bays of estates and pickups, rusted bolts (no grinder, no
## go; the grinder discs make them quicker), the rattle gun's chaining, wrecker arms on bays,
## Wash Bay Gofers carrying, the lane rule pushing the player out of the lanes now and then,
## shifts ending at the clock. Prints when each purchase and quota set lands and how long the
## Wash Bay took. Run:
##   godot --headless -s res://tools/pacing_sim_wash_bay.gd
## Uses the real GameState (prices, shop unlocks, quotas), so balance changes show up here.

# --- Player model (seconds, metres) ---
const AIM_PER_BOLT := 0.5
const CHAIN_AIM := 0.1           # a rattle gun runs on to the part's next bolt by itself
const AIM_PER_PART := 1.5
const WALK_TO_CHUTE := 32.0      # from an average bay to the doorway, the hallway, and the Workshop Chute
const RUN_SPEED := 6.0
const PICKUP_DEPOSIT := 1.5
const HOLD_TO_SCRAP := 1.0
const CLOCK_TRIP := 90.0         # back down the hallway to the Workshop's clock, and back
const SHOP_TRIP := 8.0
const ARRIVAL := 30.0            # down the hallway from the Workshop, and a look round
const DT := 0.25
const MAX_MINUTES := 300.0
## The lane rule: about once every this many seconds of shift the bells ring and the player
## steps out of the lane for the run (window + run + return, minus the work done at the edge).
const RULE_EVERY := 150.0
const RULE_COST := 12.0
## Kit and cash at the end of the Showroom (pacing_sim_area.gd area=showroom). Cash is the
## key's price plus what's left over.
const START_OWNED := {&"spanner": 1, &"dual_spanners": 1, &"ratchet": 1, &"dual_ratchets": 1,
	&"showroom_key": 1, &"crowbar": 1, &"showroom_plinths": 2, &"gofer_warp": 1,
	&"engine_hoist": 1, &"sack_trolley": 1, &"flatbed_cart": 1, &"back_lot_key": 1, &"gofer": 3, &"gofer_speed": 3,
	&"yard_gofer": 4, &"yard_crane": 1, &"longer_shifts": 4, &"coffee": 1, &"coffee_strength": 2, &"coffee_duration": 2,
	&"overdrive": 1, &"overdrive_strength": 2, &"overdrive_duration": 2}
const START_CASH_OVER_KEY := 2000
const START_DAY := 27
## Shopping order: save up for the first thing that isn't affordable yet.
const BUY_ORDER := [&"wash_bay_key", &"angle_grinder", &"wash_gofer", &"grinder_discs", &"rattle_gun", &"wash_arm",
	&"wash_gofer", &"wash_arm", &"wash_feeder", &"arm_speed", &"wash_gofer", &"grinder_discs",
	&"arm_speed", &"wash_gofer", &"wash_feeder", &"grinder_discs", &"arm_speed"]

const BAYS := 2
const ARM_CRUSH_DELAY := 2.0
## Gofers park in the Workshop and walk the hallway (one way with gofer_warp).
const GOFER_TRIP := 2.0 * 46.0
const GOFER_HANDLING := 1.0
const RUST_FACTOR := 2.5         # Bolt.RUST_FACTOR

var gs: Node
var t := 0.0
var log_lines: PackedStringArray = []
var rng := RandomNumberGenerator.new()
var cars_def: Array[CarDef] = []
## Each bay: null or {"def", "parts": Array of {"p": PartDef, "rusted": int}, "ready_at", "arm", "crush_at"}
var bays: Array = []
var loose: Array[PartDef] = []
var carry: Array[PartDef] = []
var gofer_free: Array[float] = []
var pending: Array = []               # [time, PartDef] Gofer deliveries
var player_busy_until := 0.0
var player_task := {}                 # {"bay": i, "entry": parts entry} while working a part
var shift_t := 0.0
var next_rule := RULE_EVERY
var rule_runs := 0
var stuck_rust_time := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	rng.seed = 7
	gs = root.get_node("GameState")
	root.get_node("Prop").muted = true
	gs.reset()
	gs.autosave_enabled = false
	for id in ["estate", "pickup"]:
		var d: CarDef = load("res://data/cars/%s.tres" % id)
		cars_def.append(d)
		print("Car: %s, %d parts, %d bolts, rust %.2f, $%d total" % [d.display_name, d.parts.size(), d.total_bolts(), d.rust, d.total_value()])
	var first := -1
	var final_index := -1
	for i in gs.quota_sets.size():
		if gs.quota_sets[i].get("area", "") == "wash_bay":
			if first < 0:
				first = i
			final_index = i
	gs.quota_index = first
	for id in START_OWNED:
		if gs.get_item(id) != null:
			gs.owned[id] = START_OWNED[id]
	gs.equip(gs.owned_tools()[-1].id)
	# Every Gofer the player owns roams to wherever they're working.
	for g in [&"gofer", &"yard_gofer"]:
		for i in gs.level(g):
			gofer_free.append(0.0)
	gs.day = START_DAY
	gs.cash = gs.price_of(&"wash_bay_key") + START_CASH_OVER_KEY
	print("Start: day %d, %s, shift %d s, $%d" % [gs.day, gs.get_tool().display_name, int(gs.shift_length()), gs.cash])
	_shop()
	_log("Into the Wash Bay")
	t += ARRIVAL
	_start_shift()
	for i in BAYS:
		bays.append(null)
		_new_car(i, 0.0)
	var done_sets := 0
	while t < MAX_MINUTES * 60.0 and gs.quota_index <= final_index:
		_tick()
		while gs.quota_index - first > done_sets:
			done_sets += 1
			_log("Wash Bay quota set %d done (%d shells crushed, $%d earned here)" % [done_sets,
				gs.get_stat(&"wash_crushed"), gs.get_stat(&"wash_earned")])
	_log("Wash Bay took %d min, to day %d: %d shells, $%d earned, %d rusted bolts cut, %d arm bolts, %d lane runs" % [
		int(t / 60.0), gs.day, gs.get_stat(&"wash_crushed"), gs.get_stat(&"wash_earned"), gs.get_stat(&"rust_cut"),
		gs.get_stat(&"arm_bolts"), rule_runs])
	_log("Cash in hand at the end: $%d; earning about $%d a minute over the last set" % [gs.cash, int(_last_rate())])
	_log("Quotas %s" % ("all done" if gs.quota_index > final_index else "NOT done"))
	print("\n".join(log_lines))
	quit()


var _rate_marks: Array = []          # [t, wash_earned] once a minute


func _last_rate() -> float:
	if _rate_marks.size() < 2:
		return 0.0
	var a = _rate_marks[maxi(_rate_marks.size() - 15, 0)]
	var b = _rate_marks[-1]
	return float(b[1] - a[1]) / maxf((b[0] - a[0]) / 60.0, 1.0)


func _log(msg: String) -> void:
	log_lines.append("%6s  %s" % ["%d:%02d" % [int(t) / 60, int(t) % 60], msg])


# --- Shifts and shopping -------------------------------------------------------------------

func _start_shift() -> void:
	gs.start_shift()
	shift_t = 0.0
	next_rule = RULE_EVERY * rng.randf_range(0.6, 1.2)
	for pw in gs.powerups:
		gs.use_powerup(pw.id)


func _end_shift() -> void:
	t += CLOCK_TRIP
	gs.clock_out()
	_shop()
	_start_shift()
	player_busy_until = t


## Each entry in BUY_ORDER means "one more level of this", in order.
func _shop() -> void:
	var offered: Array = gs.shop_items().map(func(i): return i.id)
	var want := {}
	for id in BUY_ORDER:
		want[id] = want.get(id, 0) + 1
		if gs.level(id) >= want[id] or gs.is_maxed(id):
			continue
		if id in offered and not gs.can_buy(id):
			break
		if id in offered and gs.can_buy(id):
			var price: int = gs.price_of(id)
			gs.buy(id)
			_log("Bought %s%s for $%d" % [gs.get_item(id).display_name, " %d" % gs.level(id) if gs.max_level(id) > 1 else "", price])
			if id == &"wash_gofer":
				gofer_free.append(t)
			if gs.get_item(id) is ToolDef:
				gs.equip(id)
			offered = gs.shop_items().map(func(i): return i.id)
	t += SHOP_TRIP


# --- The hall -------------------------------------------------------------------------------

func _new_car(i: int, delay: float) -> void:
	var d: CarDef = cars_def[0] if rng.randf() < 0.6 else cars_def[1]
	var parts := []
	for p in _order(d):
		var r := 0
		for b in p.bolts.size():
			if rng.randf() < d.rust:
				r += 1
		parts.append({"p": p, "rusted": r})
	bays[i] = {"def": d, "parts": parts, "ready_at": t + delay, "arm": 0.0, "crush_at": -1.0}


## Parts in an order that respects "requires", light parts first where they can go.
func _order(d: CarDef) -> Array[PartDef]:
	var out: Array[PartDef] = []
	var done := {}
	var left := d.parts.duplicate()
	while not left.is_empty():
		var moved := false
		for p in left.duplicate():
			var ok := true
			for r in p.requires:
				if not done.has(StringName(r)):
					ok = false
			if ok:
				out.append(p)
				done[p.id] = true
				left.erase(p)
				moved = true
		if not moved:
			break
	return out


func _rust_factor() -> float:
	return 1.0 + (RUST_FACTOR - 1.0) * pow(0.75, gs.level(&"grinder_discs"))


## WreckerArm.bolt_time(), worked out here (class statics that read autoloads don't run in -s scripts).
func _arm_bolt_time() -> float:
	return 7.0 / (1.0 + 0.5 * gs.level(&"arm_speed"))


func _arms() -> int:
	return mini(gs.level(&"wash_arm"), BAYS)


## The shell goes to the crusher; a new car comes in after the respawn delay.
func _crush(i: int) -> void:
	var s = bays[i]
	gs.add_cash(s.def.shell_value)
	gs.bump_stat(&"wash_earned", s.def.shell_value)
	gs.bump_stat(&"wash_crushed")
	gs.bump_stat(&"crushed")
	if player_task.get("bay", -1) == i:
		player_task = {}
	var delay := 10.0 / pow(2.0, gs.level(&"wash_feeder"))
	_new_car(i, delay)


func _pay(p: PartDef) -> void:
	gs.add_cash(p.value)
	gs.bump_stat(&"wash_earned", p.value)
	gs.bump_stat(StringName("wash." + p.category))
	gs.bump_stat(StringName("delivered." + p.category))
	gs.bump_stat(&"delivered")


## A part the player can take now: its parents are off (it's first in order among those left
## whose requires are met), and without the grinder it has no rusted bolts.
func _workable(s, e) -> bool:
	for r in e.p.requires:
		for o in s.parts:
			if o.p.id == StringName(r):
				return false
	return e.rusted == 0 or gs.owns(&"angle_grinder")


func _tick() -> void:
	t += DT
	shift_t += DT
	gs.tick_shift(DT)
	if int(t) % 60 == 0 and fmod(t, 60.0) < DT:
		_rate_marks.append([t, gs.get_stat(&"wash_earned")])
	if gs.is_time_up():
		_end_shift()
		return
	pending.sort_custom(func(a, b): return a[0] < b[0])
	while not pending.is_empty() and pending[0][0] <= t:
		_pay(pending.pop_front()[1])
	# Free Gofers pick up loose light and medium parts.
	for gi in gofer_free.size():
		if gofer_free[gi] > t:
			continue
		for p in loose:
			if p.weight != PartDef.Weight.HEAVY:
				loose.erase(p)
				var speed: float = 2.2 * (1.0 + 0.3 * gs.level(&"gofer_speed")) * gs.powerup_multiplier(&"overdrive")
				gofer_free[gi] = t + GOFER_TRIP * (0.5 if gs.owns(&"gofer_warp") else 1.0) / speed + GOFER_HANDLING
				pending.append([gofer_free[gi], p])
				break
	# Arms, one each on the first bays. They take rust slowly, grinder or not.
	for i in _arms():
		var s = bays[i]
		if s == null or s.ready_at > t:
			continue
		if s.parts.is_empty():
			if s.crush_at < 0.0:
				s.crush_at = t + ARM_CRUSH_DELAY
			elif t >= s.crush_at:
				_crush(i)
			continue
		var e = s.parts[0]
		var p: PartDef = e.p
		var work: float = p.bolts.size() - e.rusted + e.rusted * _rust_factor()
		s.arm += DT * gs.powerup_multiplier(&"overdrive") / _arm_bolt_time()
		if s.arm >= work:
			s.arm = 0.0
			s.parts.pop_front()
			gs.bump_stat(&"arm_bolts", p.bolts.size())
			gs.bump_stat(&"rust_cut", e.rusted)
			loose.append(p)
	# The lane rule.
	if shift_t >= next_rule:
		next_rule = shift_t + RULE_EVERY * rng.randf_range(0.6, 1.4)
		rule_runs += 1
		player_busy_until = maxf(player_busy_until, t) + RULE_COST
	_player()


func _player() -> void:
	if player_busy_until > t:
		return
	if not player_task.is_empty():
		var s = bays[player_task.bay]
		var e = player_task.entry
		player_task = {}
		if s != null and e in s.parts:
			s.parts.erase(e)
			gs.bump_stat(&"bolts", e.p.bolts.size())
			gs.bump_stat(&"rust_cut", e.rusted)
			if e.p.weight == PartDef.Weight.HEAVY or gofer_free.is_empty():
				carry.append(e.p)
			else:
				loose.append(e.p)
	var slots := 0
	var heavy := false
	for p in carry:
		slots += p.hand_slots()
		heavy = heavy or p.weight == PartDef.Weight.HEAVY
	if slots >= gs.carry_slots() or heavy:
		_deliver()
		return
	# Work the bays no arm is on first: scrap a bare shell, else the first part that can come
	# off. Then help an arm on its car (not the part it's on; it sends the bare shell itself).
	var blocked := false
	var order: Array = range(_arms(), BAYS) + range(0, _arms())
	for i in order:
		var s = bays[i]
		var armed: bool = i < _arms()
		if s == null or s.ready_at > t:
			continue
		if s.parts.is_empty():
			if armed:
				continue
			player_busy_until = t + HOLD_TO_SCRAP + AIM_PER_PART
			_crush(i)
			return
		for e in s.parts:
			if armed and e == s.parts[0]:
				continue
			if not _workable(s, e):
				blocked = true
				continue
			var tool: ToolDef = gs.get_tool()
			var n: int = e.p.bolts.size()
			var passes := ceili(float(n) / tool.bolts_at_once)
			var aim := CHAIN_AIM if tool.chains else AIM_PER_BOLT
			var rust_extra: float = float(e.rusted) / maxf(n, 1) * (_rust_factor() - 1.0)
			player_busy_until = t + AIM_PER_PART + passes * (gs.bolt_time(tool) * (1.0 + rust_extra) + aim)
			player_task = {"bay": i, "entry": e}
			return
	# Nothing to strip: fetch heavy parts the arms left, or carry what's in hand.
	for p in loose:
		if p.weight == PartDef.Weight.HEAVY or gofer_free.is_empty():
			loose.erase(p)
			carry.append(p)
			player_busy_until = t + 2.0
			return
	if not carry.is_empty():
		_deliver()
		return
	if blocked:
		stuck_rust_time += 1.0
	player_busy_until = t + 1.0


func _deliver() -> void:
	var speed := RUN_SPEED
	for p in carry:
		if p.weight == PartDef.Weight.HEAVY:
			speed = minf(speed, RUN_SPEED * 0.45)
	player_busy_until = t + WALK_TO_CHUTE / speed + WALK_TO_CHUTE / RUN_SPEED + PICKUP_DEPOSIT
	for p in carry:
		_pay(p)
	carry.clear()
