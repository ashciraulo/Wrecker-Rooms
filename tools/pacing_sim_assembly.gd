extends SceneTree
## Headless pacing simulator for the Assembly (area 5). Starts the moment the board reaches
## the Assembly's first set, with the kit a player has at the end of the Undercroft, and plays
## the line second by second: the player strips the first station no arm is working, wrecker
## arms strip theirs, Line Gofers carry, rush orders come and go, shifts end at the clock.
## Prints when each purchase and quota set lands and how long the Assembly took. Run:
##   godot --headless -s res://tools/pacing_sim_assembly.gd
## Uses the real GameState (prices, shop unlocks, quotas), so balance changes show up here.

# --- Player model (seconds, metres) ---
const AIM_PER_BOLT := 0.5
const CHAIN_AIM := 0.1           # a rattle gun runs on to the part's next bolt by itself
const AIM_PER_PART := 1.5
const WALK_TO_CHUTE := 34.0      # from an average station to the doorway, the hallway, and the Workshop Chute
const RUN_SPEED := 6.0
const PICKUP_DEPOSIT := 1.5
const HOLD_TO_SCRAP := 1.0
const CLOCK_TRIP := 80.0         # down the hallway to the Workshop's clock, and back
const SHOP_TRIP := 8.0
const ARRIVAL := 40.0            # first walk in through the door and a look round
const DT := 0.25
const MAX_MINUTES := 300.0
## The kit and cash a player brings from the Undercroft. Cash is about the key's price.
const START_OWNED := {&"spanner": 1, &"dual_spanners": 1, &"ratchet": 1, &"dual_ratchets": 1, &"rattle_gun": 1,
	&"engine_hoist": 1, &"sack_trolley": 1, &"flatbed_cart": 1, &"gofer": 3, &"gofer_speed": 3, &"longer_shifts": 4,
	&"yard_gofer": 4, &"wash_gofer": 3, &"under_gofer": 4, &"gofer_warp": 1,
	&"coffee": 1, &"coffee_strength": 2, &"overdrive": 1, &"overdrive_strength": 1, &"arm_speed": 2}
const START_CASH_OVER_KEY := 50000
const START_DAY := 43
## Shopping order: save up for the first thing that isn't affordable yet.
const BUY_ORDER := [&"assembly_key", &"line_gofer", &"dual_rattle_guns", &"line_arm", &"line_gofer", &"line_arm",
	&"line_gofer", &"line_gofer"]

const MOVE_TIME := 2.6
const ARRIVE_TIME := 4.0
const ARM_CRUSH_DELAY := 2.0
## Gofers come from the Workshop down the hallway (one way with gofer_warp).
const GOFER_TRIP := 2.0 * 40.0
const GOFER_HANDLING := 1.0
## Rushes: the meter fills in this long, and a car shipped takes this much off.
const FILL_TIME := 120.0
const SHIP_DRAIN := 0.45

var gs: Node
var t := 0.0
var log_lines: PackedStringArray = []
var rng := RandomNumberGenerator.new()
var cars_def: Array[CarDef] = []
## Each station: null or {"def", "parts": Array[PartDef] still on, "ready_at": time it's in place,
## "arm_progress": bolts' worth of work done on the current part, "crush_at"}
var stations: Array = [null, null]
var loose: Array[PartDef] = []        # parts on the floor waiting to be carried
var carry: Array[PartDef] = []
var gofer_free: Array[float] = []
var pending: Array = []               # [time, PartDef] Gofer deliveries
var player_busy_until := 0.0
var player_task := {}                 # {"station": i, "part": PartDef} while working a part
var rush_at: Array[float] = []
var rush_on := false
var rush_needed := 0
var backlog := 0.0
var rushes := 0
var sends := 0
var lost_value := 0
var shift_t := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	rng.seed = 5
	gs = root.get_node("GameState")
	root.get_node("Prop").muted = true
	gs.reset()
	gs.autosave_enabled = false
	for id in ["line_saloon", "line_ute"]:
		var d: CarDef = load("res://data/cars/%s.tres" % id)
		cars_def.append(d)
		print("Car: %s, %d parts, %d bolts, $%d total" % [d.display_name, d.parts.size(), d.total_bolts(), d.total_value()])
	var first := -1
	for i in gs.quota_sets.size():
		if gs.quota_sets[i].get("area", "") == "assembly":
			first = i
			break
	gs.quota_index = first
	for id in START_OWNED:
		if gs.get_item(id) != null:
			gs.owned[id] = START_OWNED[id]
	gs.equip(gs.owned_tools()[-1].id)
	# Every Gofer the player owns roams to wherever they're working.
	for g in [&"gofer", &"yard_gofer", &"wash_gofer", &"under_gofer"]:
		for i in gs.level(g):
			gofer_free.append(0.0)
	gs.day = START_DAY
	gs.cash = gs.price_of(&"assembly_key") + START_CASH_OVER_KEY
	print("Start: day %d, %s, shift %d s, $%d" % [gs.day, gs.get_tool().display_name, int(gs.shift_length()), gs.cash])
	_shop()
	_log("Into the Assembly")
	t += ARRIVAL
	_start_shift()
	for i in stations.size():
		_new_car(i, 0.0)
	var final_index := -1
	for i in gs.quota_sets.size():
		if gs.quota_sets[i].get("area", "") == "assembly":
			final_index = i
	var done_sets := 0
	while t < MAX_MINUTES * 60.0 and gs.quota_index <= final_index:
		_tick()
		while gs.quota_index - first > done_sets:
			done_sets += 1
			_log("Assembly quota set %d done (%d cars shipped)" % [done_sets, gs.get_stat(&"line_shipped")])
	_log("Assembly took %d min, to day %d: %d cars shipped (%d sent on), $%d earned on the line, %d rushes, $%d lost to SEND" % [
		int(t / 60.0), gs.day, gs.get_stat(&"line_shipped"), sends, gs.get_stat(&"line_earned"), rushes, lost_value])
	_log("Quotas %s" % ("all done" if gs.quota_index > final_index else "NOT done"))
	print("\n".join(log_lines))
	quit()


func _log(msg: String) -> void:
	log_lines.append("%6s  %s" % ["%d:%02d" % [int(t) / 60, int(t) % 60], msg])


# --- Shifts and shopping -------------------------------------------------------------------

func _start_shift() -> void:
	gs.start_shift()
	shift_t = 0.0
	for pw in gs.powerups:
		gs.use_powerup(pw.id)
	rush_at.clear()
	var n := 2 if gs.get_stat(&"line_days") >= 3 else 1
	var length: float = gs.shift_length()
	for i in n:
		rush_at.append(rng.randf_range(minf(50.0, length * 0.3), length - 45.0))
	rush_at.sort()


func _end_shift() -> void:
	t += CLOCK_TRIP
	gs.clock_out()
	gs.bump_stat(&"line_days")
	rush_on = false
	backlog = 0.0
	_shop()
	_start_shift()
	player_busy_until = t


## Each entry in BUY_ORDER means "one more level of this", in order.
func _shop() -> void:
	var offered: Array = gs.shop_items().map(func(i): return i.id)
	var want := {}
	for id in BUY_ORDER:
		want[id] = want.get(id, 0) + 1
		if gs.level(id) >= want[id]:
			continue
		if id in offered and not gs.is_maxed(id) and not gs.can_buy(id):
			break
		if id in offered and gs.can_buy(id):
			var price: int = gs.price_of(id)
			gs.buy(id)
			_log("Bought %s%s for $%d" % [gs.get_item(id).display_name, " %d" % gs.level(id) if gs.max_level(id) > 1 else "", price])
			if id == &"line_gofer":
				gofer_free.append(t)
			offered = gs.shop_items().map(func(i): return i.id)
	t += SHOP_TRIP


# --- The line ----------------------------------------------------------------------------

func _new_car(i: int, delay: float) -> void:
	var d: CarDef = cars_def[0] if rng.randf() < 0.6 else cars_def[1]
	stations[i] = {"def": d, "parts": _order(d), "ready_at": t + delay, "arm": 0.0, "crush_at": -1.0}


## Parts in an order that respects "requires" (the same order a player or arm takes them).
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
	# Arms and players take light parts first where they can.
	return out


## WreckerArm.bolt_time(), worked out here (class statics that read autoloads don't run in -s scripts).
func _arm_bolt_time() -> float:
	return 7.0 / (1.0 + 0.5 * gs.level(&"arm_speed"))


func _arms() -> int:
	return mini(gs.level(&"line_arm"), stations.size())


## A car leaves station i: everything behind moves up, a new one comes in at the back.
func _ship(i: int) -> void:
	var s = stations[i]
	gs.add_cash(s.def.shell_value)
	gs.bump_stat(&"line_earned", s.def.shell_value)
	gs.bump_stat(&"line_crushed")
	gs.bump_stat(&"crushed")
	gs.bump_stat(&"line_shipped")
	if player_task.get("station", -1) == i:
		player_task = {}
	for j in range(i, stations.size() - 1):
		stations[j] = stations[j + 1]
		if stations[j] != null:
			stations[j].ready_at = maxf(stations[j].ready_at, t + MOVE_TIME)
		if player_task.get("station", -1) == j + 1:
			player_task.station = j
	_new_car(stations.size() - 1, MOVE_TIME + ARRIVE_TIME)
	if rush_on:
		backlog = maxf(backlog - SHIP_DRAIN, 0.0)
		rush_needed -= 1
		if rush_needed <= 0:
			rush_on = false
			backlog = 0.0


func _pay(p: PartDef) -> void:
	gs.add_cash(p.value)
	gs.bump_stat(&"line_earned", p.value)
	gs.bump_stat(StringName("line." + p.category))
	gs.bump_stat(StringName("delivered." + p.category))


func _tick() -> void:
	t += DT
	shift_t += DT
	gs.tick_shift(DT)
	if gs.is_time_up():
		_end_shift()
		return
	# Gofer deliveries landing.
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
	# Arms.
	for i in _arms():
		var s = stations[i]
		if s == null or s.ready_at > t:
			continue
		if s.parts.is_empty():
			if s.crush_at < 0.0:
				s.crush_at = t + ARM_CRUSH_DELAY
			elif t >= s.crush_at:
				_ship(i)
			continue
		var p: PartDef = s.parts[0]
		s.arm += DT * gs.powerup_multiplier(&"overdrive") / _arm_bolt_time()
		if s.arm >= p.bolts.size():
			s.arm = 0.0
			s.parts.pop_front()
			loose.append(p)
	# Rushes.
	if not rush_at.is_empty() and shift_t >= rush_at[0]:
		rush_at.pop_front()
		rush_on = true
		rushes += 1
		backlog = 0.0
		rush_needed = 1 if gs.get_stat(&"line_days") < 2 else 2
	if rush_on:
		backlog += DT / FILL_TIME
		if backlog >= 0.9 and player_busy_until <= t + 2.0:
			_send_head()
	_player()


## The player pulls SEND on the head car (losing what's left on it).
func _send_head() -> void:
	for i in stations.size():
		var s = stations[i]
		if s != null and s.ready_at <= t:
			for p in s.parts:
				lost_value += p.value
			sends += 1
			gs.bump_stat(&"line_sent")
			t += 4.0  # walking to the lever
			_ship(i)
			return


func _player() -> void:
	if player_busy_until > t:
		return
	# Finish the part being worked: it drops beside the car.
	if not player_task.is_empty():
		var s = stations[player_task.station]
		var p: PartDef = player_task.part
		player_task = {}
		if s != null and p in s.parts:
			s.parts.erase(p)
			if p.weight == PartDef.Weight.HEAVY or gofer_free.is_empty():
				carry.append(p)
			else:
				loose.append(p)
	# Deliver when the hands are full or carrying something heavy.
	var slots := 0
	var heavy := false
	for p in carry:
		slots += p.hand_slots()
		heavy = heavy or p.weight == PartDef.Weight.HEAVY
	if slots >= gs.carry_slots() or heavy:
		_deliver()
		return
	# Work the first station no arm is on; then help an arm with the part after the one it is on.
	var order: Array = range(_arms(), stations.size()) + range(0, _arms())
	for i in order:
		var s = stations[i]
		var armed: bool = i < _arms()
		if s == null or s.ready_at > t:
			continue
		if armed and s.parts.size() < 2:
			continue
		if s.parts.is_empty():
			player_busy_until = t + HOLD_TO_SCRAP + AIM_PER_PART
			_ship(i)
			return
		var p: PartDef = s.parts[1] if armed else s.parts[0]
		var tool: ToolDef = gs.get_tool()
		var passes := ceili(float(p.bolts.size()) / tool.bolts_at_once)
		var aim := CHAIN_AIM if tool.chains else AIM_PER_BOLT
		player_busy_until = t + AIM_PER_PART + passes * (gs.bolt_time(tool) + aim)
		player_task = {"station": i, "part": p}
		gs.bump_stat(&"bolts", p.bolts.size())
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
	player_busy_until = t + 1.0


func _deliver() -> void:
	var speed := RUN_SPEED
	for p in carry:
		if p.weight == PartDef.Weight.HEAVY:
			speed = minf(speed, RUN_SPEED * 0.45)
	player_busy_until = t + WALK_TO_CHUTE / speed + WALK_TO_CHUTE / RUN_SPEED + PICKUP_DEPOSIT
	for p in carry:
		_pay(p)
		gs.bump_stat(&"delivered")
	carry.clear()
