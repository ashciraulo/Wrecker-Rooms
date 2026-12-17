extends SceneTree
## Headless pacing simulator for the newer areas (Showroom, Staff Quarters, Pipeworks), one at
## a time. Starts the moment the board reaches the area's first set, with the kit a player
## has at the end of the area before, and plays it second by second: the area's bays, glued or
## rusted bolts, the player stripping, carrying parts back to the Workshop Chute through the
## passage, the Workshop Gofers helping, the area's rule taking the player off work now and
## then, shifts ending at the clock. Prints each purchase and set and how long the area took.
## Run:
##   godot --headless -s res://tools/pacing_sim_area.gd -- area=showroom
## Uses the real GameState (prices, shop unlocks, quotas), so balance changes show up here.

# --- Player model (seconds, metres) ---
const AIM_PER_BOLT := 0.5
const CHAIN_AIM := 0.1
const AIM_PER_PART := 1.5
const RUN_SPEED := 6.0
const PICKUP_DEPOSIT := 1.5
const HOLD_TO_SCRAP := 1.0
const SHOP_TRIP := 8.0
const DT := 0.25
const MAX_MINUTES := 240.0
const GOFER_HANDLING := 1.0
const RUST_FACTOR := 2.5         # Bolt.RUST_FACTOR
const GLUE_FACTOR := 1.6         # Bolt.GLUE_FACTOR

## Per area: cars (id -> weight), bays, walk from an average bay to the Workshop Chute (m),
## clock trip at the end of a shift (s), the rule's cost per trigger and how often (s), the
## tool each stuck bolt needs, the respawn upgrade, the kit and day you arrive with (cash is
## the key's price plus `over`), and the shopping order.
const AREAS := {
	"showroom": {
		"cars": {&"demo_saloon": 0.6, &"demo_ute": 0.4}, "bays": 2, "walk": 42.0, "clock": 45.0,
		"rule_every": 170.0, "rule_cost": 22.0, "stuck": &"crowbar", "respawn": &"showroom_plinths", "respawn_base": 12.0,
		"day": 22, "over": 1000,
		"owned": {&"spanner": 1, &"dual_spanners": 1, &"ratchet": 1, &"dual_ratchets": 1, &"engine_hoist": 1,
			&"sack_trolley": 1, &"flatbed_cart": 1, &"back_lot_key": 1, &"gofer": 3, &"gofer_speed": 3, &"yard_gofer": 4,
			&"yard_crane": 1, &"longer_shifts": 4, &"coffee": 1, &"coffee_strength": 2, &"coffee_duration": 2,
			&"overdrive": 1, &"overdrive_strength": 2, &"overdrive_duration": 2},
		"buy": [&"showroom_key", &"crowbar", &"showroom_plinths", &"gofer_warp", &"showroom_plinths"],
	},
	"quarters": {
		"cars": {&"staff_saloon": 0.55, &"staff_ute": 0.45}, "bays": 2, "walk": 40.0, "clock": 45.0,
		"rule_every": 170.0, "rule_cost": 14.0, "stuck": &"", "respawn": &"night_porters", "respawn_base": 12.0,
		"day": 32, "over": 8000,
		"owned": {&"spanner": 1, &"dual_spanners": 1, &"ratchet": 1, &"dual_ratchets": 1, &"rattle_gun": 1, &"engine_hoist": 1,
			&"sack_trolley": 1, &"flatbed_cart": 1, &"back_lot_key": 1, &"showroom_key": 1, &"crowbar": 1, &"showroom_plinths": 2,
			&"wash_bay_key": 1, &"angle_grinder": 1, &"grinder_discs": 3, &"wash_gofer": 3, &"wash_arm": 2, &"arm_speed": 3,
			&"wash_feeder": 2, &"gofer_warp": 1, &"gofer": 3, &"gofer_speed": 3, &"yard_gofer": 4, &"yard_crane": 1, &"longer_shifts": 4,
			&"coffee": 1, &"coffee_strength": 2, &"coffee_duration": 2, &"overdrive": 1, &"overdrive_strength": 2, &"overdrive_duration": 2},
		"buy": [&"quarters_key", &"parts_magnet", &"night_porters", &"night_porters"],
	},
	"pipeworks": {
		"cars": {&"boiler_saloon": 0.55, &"boiler_ute": 0.45}, "bays": 2, "walk": 46.0, "clock": 50.0,
		"rule_every": 170.0, "rule_cost": 24.0, "stuck": &"angle_grinder", "respawn": &"service_rails", "respawn_base": 12.0,
		"day": 38, "over": 40000,
		"owned": {&"spanner": 1, &"dual_spanners": 1, &"ratchet": 1, &"dual_ratchets": 1, &"rattle_gun": 1, &"engine_hoist": 1,
			&"sack_trolley": 1, &"flatbed_cart": 1, &"back_lot_key": 1, &"showroom_key": 1, &"crowbar": 1, &"showroom_plinths": 2,
			&"wash_bay_key": 1, &"angle_grinder": 1, &"grinder_discs": 3, &"wash_gofer": 4, &"wash_arm": 2, &"arm_speed": 3,
			&"wash_feeder": 2, &"gofer_warp": 1, &"quarters_key": 1, &"parts_magnet": 1, &"night_porters": 2, &"undercroft_key": 1,
			&"torch_battery": 3, &"under_gofer": 4, &"lift_line": 2, &"gofer": 3, &"gofer_speed": 3, &"yard_gofer": 4,
			&"yard_crane": 1, &"longer_shifts": 4, &"coffee": 1, &"coffee_strength": 2, &"coffee_duration": 2,
			&"overdrive": 1, &"overdrive_strength": 2, &"overdrive_duration": 2},
		"buy": [&"pipeworks_key", &"air_lines", &"service_rails", &"air_lines", &"service_rails", &"air_lines"],
	},
}
## Gofers that help in an area: every Gofer the player owns (the roaming pool), trip there
## and back to the Workshop Chute.
const GOFER_IDS := [&"gofer", &"yard_gofer", &"wash_gofer", &"under_gofer"]

var cfg: Dictionary
var area := "showroom"
var prefix := ""
var gs: Node
var t := 0.0
var log_lines: PackedStringArray = []
var rng := RandomNumberGenerator.new()
var cars_def: Array[CarDef] = []
var car_w: Array[float] = []
var bays: Array = []
var loose: Array[PartDef] = []
var carry: Array[PartDef] = []
var gofer_free: Array[float] = []
var pending: Array = []
var player_busy_until := 0.0
var player_task := {}
var shift_t := 0.0
var next_rule := 0.0
var rule_runs := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("area="):
			area = a.substr(5)
	_run.call_deferred()


func _run() -> void:
	rng.seed = 7
	cfg = AREAS[area]
	gs = root.get_node("GameState")
	root.get_node("Prop").muted = true
	gs.reset()
	gs.autosave_enabled = false
	for id in cfg.cars:
		var d: CarDef = load("res://data/cars/%s.tres" % id)
		cars_def.append(d)
		car_w.append(cfg.cars[id])
		print("Car: %s, %d parts, %d bolts, glue %.2f, rust %.2f, $%d total" % [d.display_name, d.parts.size(), d.total_bolts(), d.glue, d.rust, d.total_value()])
	prefix = {"showroom": "show", "quarters": "quarters", "pipeworks": "pipe"}[area]
	var first: int = gs.area_first_set(area)
	var final_index := first
	for i in gs.quota_sets.size():
		if gs.quota_sets[i].get("area", "") == area:
			final_index = i
	gs.quota_index = first
	for id in cfg.owned:
		if gs.get_item(id) != null:
			gs.owned[id] = cfg.owned[id]
	gs.equip(gs.owned_tools()[-1].id)
	gs.day = cfg.day
	gs.cash = gs.price_of(StringName(area + "_key")) + cfg.over
	var gofers := 0
	for g in GOFER_IDS:
		gofers += gs.level(g)
	for i in gofers:
		gofer_free.append(0.0)
	print("Start: day %d, %s, shift %d s, $%d, %d Gofers" % [gs.day, gs.get_tool().display_name, int(gs.shift_length()), gs.cash, gofers])
	_shop()
	_log("Into the %s" % area)
	_start_shift()
	for i in cfg.bays:
		bays.append(null)
		_new_car(i, 0.0)
	var done_sets := 0
	while t < MAX_MINUTES * 60.0 and gs.quota_index <= final_index:
		_tick()
		while gs.quota_index - first > done_sets:
			done_sets += 1
			_log("%s set %d done (%d shells, $%d earned here)" % [area, done_sets,
				gs.get_stat(StringName(prefix + "_crushed")), gs.get_stat(StringName(prefix + "_earned"))])
	_log("%s took %d min, to day %d: %d shells, $%d earned, %d rule triggers" % [area, int(t / 60.0), gs.day,
		gs.get_stat(StringName(prefix + "_crushed")), gs.get_stat(StringName(prefix + "_earned")), rule_runs])
	_log("Cash at the end: $%d; earning about $%d a minute over the last 15 min" % [gs.cash, int(_last_rate())])
	_log("Quotas %s" % ("all done" if gs.quota_index > final_index else "NOT done"))
	print("\n".join(log_lines))
	quit()


var _rate_marks: Array = []


func _last_rate() -> float:
	if _rate_marks.size() < 2:
		return 0.0
	var a = _rate_marks[maxi(_rate_marks.size() - 15, 0)]
	var b = _rate_marks[-1]
	return float(b[1] - a[1]) / maxf((b[0] - a[0]) / 60.0, 1.0)


func _log(msg: String) -> void:
	log_lines.append("%6s  %s" % ["%d:%02d" % [int(t) / 60, int(t) % 60], msg])


func _start_shift() -> void:
	gs.start_shift()
	shift_t = 0.0
	next_rule = cfg.rule_every * rng.randf_range(0.6, 1.2)
	for pw in gs.powerups:
		gs.use_powerup(pw.id)


func _end_shift() -> void:
	t += cfg.clock
	gs.clock_out()
	_shop()
	_start_shift()
	player_busy_until = t


func _shop() -> void:
	var offered: Array = gs.shop_items().map(func(i): return i.id)
	var want := {}
	for id in cfg.buy:
		want[id] = want.get(id, 0) + 1
		if gs.level(id) >= want[id] or gs.is_maxed(id):
			continue
		if id in offered and not gs.can_buy(id):
			break
		if id in offered and gs.can_buy(id):
			var price: int = gs.price_of(id)
			gs.buy(id)
			_log("Bought %s%s for $%d" % [gs.get_item(id).display_name, " %d" % gs.level(id) if gs.max_level(id) > 1 else "", price])
			offered = gs.shop_items().map(func(i): return i.id)
	t += SHOP_TRIP


func _new_car(i: int, delay: float) -> void:
	var r := rng.randf()
	var d: CarDef = cars_def[-1]
	for k in cars_def.size():
		r -= car_w[k]
		if r <= 0.0:
			d = cars_def[k]
			break
	var parts := []
	for p in _order(d):
		var stuck := 0
		for b in p.bolts.size():
			if rng.randf() < d.glue + d.rust:
				stuck += 1
		parts.append({"p": p, "stuck": stuck})
	bays[i] = {"def": d, "parts": parts, "ready_at": t + delay}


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


func _stuck_factor(d: CarDef) -> float:
	if d.rust > 0.0:
		return 1.0 + (RUST_FACTOR - 1.0) * pow(0.75, gs.level(&"grinder_discs"))
	return GLUE_FACTOR


func _crush(i: int) -> void:
	var s = bays[i]
	gs.add_cash(s.def.shell_value)
	gs.bump_stat(StringName(prefix + "_earned"), s.def.shell_value)
	gs.bump_stat(StringName(prefix + "_crushed"))
	gs.bump_stat(&"crushed")
	if player_task.get("bay", -1) == i:
		player_task = {}
	_new_car(i, cfg.respawn_base / pow(2.0, gs.level(cfg.respawn)))


func _pay(p: PartDef) -> void:
	gs.add_cash(p.value)
	gs.bump_stat(StringName(prefix + "_earned"), p.value)
	gs.bump_stat(StringName(prefix + "." + p.category))
	gs.bump_stat(StringName("delivered." + p.category))
	gs.bump_stat(&"delivered")


func _workable(s, e) -> bool:
	for r in e.p.requires:
		for o in s.parts:
			if o.p.id == StringName(r):
				return false
	return e.stuck == 0 or cfg.stuck == &"" or gs.owns(cfg.stuck)


func _tick() -> void:
	t += DT
	shift_t += DT
	gs.tick_shift(DT)
	if int(t) % 60 == 0 and fmod(t, 60.0) < DT:
		_rate_marks.append([t, gs.get_stat(StringName(prefix + "_earned"))])
	if gs.is_time_up():
		_end_shift()
		return
	pending.sort_custom(func(a, b): return a[0] < b[0])
	while not pending.is_empty() and pending[0][0] <= t:
		_pay(pending.pop_front()[1])
	for gi in gofer_free.size():
		if gofer_free[gi] > t:
			continue
		for p in loose:
			if p.weight != PartDef.Weight.HEAVY:
				loose.erase(p)
				var speed: float = 2.2 * (1.0 + 0.3 * gs.level(&"gofer_speed")) * gs.powerup_multiplier(&"overdrive")
				# With gofer_warp the part goes straight down the Chute: the Gofer only walks out.
				var trip: float = (1.0 if gs.owns(&"gofer_warp") else 2.0) * cfg.walk
				gofer_free[gi] = t + trip / speed + GOFER_HANDLING
				pending.append([gofer_free[gi], p])
				break
	if shift_t >= next_rule:
		next_rule = shift_t + cfg.rule_every * rng.randf_range(0.6, 1.4)
		rule_runs += 1
		gs.bump_stat(StringName({"showroom": "phones_answered", "quarters": "roll_calls", "pipeworks": "valves_bled"}[area]))
		player_busy_until = maxf(player_busy_until, t) + cfg.rule_cost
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
			if s.def.glue > 0.0:
				gs.bump_stat(&"glue_pried", e.stuck)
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
	for i in cfg.bays:
		var s = bays[i]
		if s == null or s.ready_at > t:
			continue
		if s.parts.is_empty():
			player_busy_until = t + HOLD_TO_SCRAP + AIM_PER_PART
			_crush(i)
			return
		for e in s.parts:
			if not _workable(s, e):
				continue
			var tool: ToolDef = gs.get_tool()
			var n: int = e.p.bolts.size()
			var passes := ceili(float(n) / tool.bolts_at_once)
			var aim := CHAIN_AIM if tool.chains else AIM_PER_BOLT
			var extra: float = float(e.stuck) / maxf(n, 1) * (_stuck_factor(s.def) - 1.0)
			player_busy_until = t + AIM_PER_PART + passes * (gs.bolt_time(tool) * (1.0 + extra) + aim)
			player_task = {"bay": i, "entry": e}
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
	player_busy_until = t + cfg.walk / speed + cfg.walk / RUN_SPEED + PICKUP_DEPOSIT
	for p in carry:
		_pay(p)
	carry.clear()
