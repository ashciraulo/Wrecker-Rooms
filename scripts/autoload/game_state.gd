extends Node
## Global run state: cash, owned tools and upgrades, stats, quotas, and save/load.

signal cash_changed(cash: int, delta: int)
signal stats_changed
signal item_bought(id: StringName)
signal tool_equipped(tool: ToolDef)
signal quotas_changed
signal quota_set_completed(index: int)
## Shifts. The horror thread hooks these; see docs in the "Shifts" section below.
signal shift_started(day: int)
signal shift_time_up(day: int)
signal clocked_out(day: int, summary: Dictionary)
signal shift_failed(day: int, reason: String)
signal powerup_used(id: StringName)
signal powerup_ended(id: StringName)

const BASE_BOLT_TIME := 2.0
const SAVE_PATH := "user://save.json"
const SAVE_VERSION := 4
## Base shift length in seconds; each "Longer shifts" level adds SHIFT_PER_LEVEL.
const BASE_SHIFT := 240.0
const SHIFT_PER_LEVEL := 60.0

const TOOL_PATHS := [
	"res://data/tools/spanner.tres",
	"res://data/tools/dual_spanners.tres",
	"res://data/tools/ratchet.tres",
	"res://data/tools/dual_ratchets.tres",
	"res://data/tools/rattle_gun.tres",
	"res://data/tools/dual_rattle_guns.tres",
]
const UPGRADE_PATHS := [
	"res://data/upgrades/engine_hoist.tres",
	"res://data/upgrades/sack_trolley.tres",
	"res://data/upgrades/gofer.tres",
	"res://data/upgrades/gofer_speed.tres",
	"res://data/upgrades/flatbed_cart.tres",
	"res://data/upgrades/longer_shifts.tres",
	"res://data/upgrades/coffee.tres",
	"res://data/upgrades/coffee_duration.tres",
	"res://data/upgrades/coffee_strength.tres",
	"res://data/upgrades/overdrive.tres",
	"res://data/upgrades/overdrive_duration.tres",
	"res://data/upgrades/overdrive_strength.tres",
	"res://data/upgrades/crowbar.tres",
	"res://data/upgrades/angle_grinder.tres",
	"res://data/upgrades/grinder_discs.tres",
	"res://data/upgrades/arm_speed.tres",
	"res://data/upgrades/parts_magnet.tres",
	"res://data/upgrades/air_lines.tres",
]
const POWERUP_PATHS := [
	"res://data/powerups/coffee.tres",
	"res://data/powerups/overdrive.tres",
]
## Quota files in play order; their sets are joined into one list. Each set is tagged with
## the area its file belongs to.
const QUOTA_PATHS := {"workshop": "res://data/quotas/workshop.json"}

var tools: Array[ToolDef] = []
var upgrades: Array[UpgradeDef] = []
var powerups: Array[PowerupDef] = []
var quota_sets: Array = []

var cash: int = 0
## Item id -> level owned. Tools and one-off upgrades are level 1.
var owned: Dictionary = {}
var equipped: StringName = &"spanner"
var stats: Dictionary = {}
var flags: Dictionary = {}
var quota_index: int = 0
var play_time: float = 0.0

## The day you're on, or about to start when between shifts. Starts at 1.
var day: int = 1
## True from clock-in until clock_out() or fail_shift(), including overtime.
var shift_active := false
## Seconds left on the shift timer (0 once it runs out).
var shift_time_left := 0.0
## Seconds since the timer hit zero without clocking out.
var overtime := 0.0
## Powerup id -> seconds left while active.
var powerup_time: Dictionary = {}
## Powerups already used this shift.
var powerups_used: Dictionary = {}
## Seconds between fail_shift() and the automatic reload. Negative: the caller
## shows its own failure screen and calls reload_after_failure() itself.
var failure_reload_delay := 3.0
## Tests turn this off so they never write the real save file.
var autosave_enabled := true
var _time_up_fired := false
var _shift_start_stats: Dictionary = {}


func _ready() -> void:
	_setup_input()
	_apply_display_settings()
	for p in TOOL_PATHS:
		tools.append(load(p))
	for p in UPGRADE_PATHS:
		upgrades.append(load(p))
	for p in POWERUP_PATHS:
		powerups.append(load(p))
	for area in QUOTA_PATHS:
		var f := FileAccess.open(QUOTA_PATHS[area], FileAccess.READ)
		for q in JSON.parse_string(f.get_as_text()).sets:
			q["area"] = area
			quota_sets.append(q)
	reset()


# --- Display ----------------------------------------------------------------------

const DISPLAY_CFG := "user://display.cfg"


func is_fullscreen() -> bool:
	var m := DisplayServer.window_get_mode()
	return m == DisplayServer.WINDOW_MODE_FULLSCREEN or m == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


## Switches between fullscreen and a window, and remembers the choice.
func set_fullscreen(on: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
	var cfg := ConfigFile.new()
	cfg.load(DISPLAY_CFG)
	cfg.set_value("display", "fullscreen", on)
	cfg.save(DISPLAY_CFG)


## Fullscreen by default on first launch; afterwards whatever the player last chose.
func _apply_display_settings() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var cfg := ConfigFile.new()
	cfg.load(DISPLAY_CFG)
	if cfg.get_value("display", "fullscreen", true):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_fullscreen"):
		set_fullscreen(not is_fullscreen())
		get_viewport().set_input_as_handled()


func _setup_input() -> void:
	var keys := {
		&"move_forward": [KEY_W, KEY_UP], &"move_back": [KEY_S, KEY_DOWN],
		&"move_left": [KEY_A, KEY_LEFT], &"move_right": [KEY_D, KEY_RIGHT],
		&"sprint": [KEY_SHIFT], &"jump": [KEY_SPACE], &"interact": [KEY_E, KEY_F],
		&"drop": [KEY_Q], &"pause": [KEY_ESCAPE, KEY_P],
		&"tool_1": [KEY_1], &"tool_2": [KEY_2], &"tool_3": [KEY_3], &"tool_4": [KEY_4],
		&"tool_5": [KEY_5], &"tool_6": [KEY_6],
		&"toggle_fullscreen": [KEY_F11],
		&"powerup_1": [KEY_R], &"powerup_2": [KEY_T],
	}
	var mouse := {&"use": MOUSE_BUTTON_LEFT, &"throw": MOUSE_BUTTON_RIGHT,
		&"tool_prev": MOUSE_BUTTON_WHEEL_UP, &"tool_next": MOUSE_BUTTON_WHEEL_DOWN}
	var pad_buttons := {&"jump": JOY_BUTTON_A, &"interact": JOY_BUTTON_X, &"drop": JOY_BUTTON_B,
		&"throw": JOY_BUTTON_RIGHT_SHOULDER, &"tool_next": JOY_BUTTON_DPAD_RIGHT,
		&"tool_prev": JOY_BUTTON_DPAD_LEFT, &"pause": JOY_BUTTON_START, &"sprint": JOY_BUTTON_LEFT_STICK,
		&"powerup_1": JOY_BUTTON_Y, &"powerup_2": JOY_BUTTON_LEFT_SHOULDER}
	var pad_axes := {&"move_left": [JOY_AXIS_LEFT_X, -1.0], &"move_right": [JOY_AXIS_LEFT_X, 1.0],
		&"move_forward": [JOY_AXIS_LEFT_Y, -1.0], &"move_back": [JOY_AXIS_LEFT_Y, 1.0],
		&"look_left": [JOY_AXIS_RIGHT_X, -1.0], &"look_right": [JOY_AXIS_RIGHT_X, 1.0],
		&"look_up": [JOY_AXIS_RIGHT_Y, -1.0], &"look_down": [JOY_AXIS_RIGHT_Y, 1.0],
		&"use": [JOY_AXIS_TRIGGER_RIGHT, 1.0]}
	for action in [&"move_forward", &"move_back", &"move_left", &"move_right", &"sprint", &"jump",
			&"interact", &"drop", &"pause", &"tool_1", &"tool_2", &"tool_3", &"tool_4", &"tool_5", &"tool_6", &"use", &"throw",
			&"tool_prev", &"tool_next", &"look_left", &"look_right", &"look_up", &"look_down",
			&"toggle_fullscreen", &"powerup_1", &"powerup_2"]:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.2)
		for k in keys.get(action, []):
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(action, e)
		if mouse.has(action):
			var m := InputEventMouseButton.new()
			m.button_index = mouse[action]
			InputMap.action_add_event(action, m)
		if pad_buttons.has(action):
			var j := InputEventJoypadButton.new()
			j.button_index = pad_buttons[action]
			InputMap.action_add_event(action, j)
		if pad_axes.has(action):
			var a := InputEventJoypadMotion.new()
			a.axis = pad_axes[action][0]
			a.axis_value = pad_axes[action][1]
			InputMap.action_add_event(action, a)


func _process(delta: float) -> void:
	play_time += delta
	tick_shift(delta)


# A paid socket belongs to a numbered chassis. Refit it between shifts.
const FLEET_KEYS := [&"back_lot_key", &"showroom_key", &"wash_bay_key", &"quarters_key", &"undercroft_key", &"pipeworks_key", &"assembly_key"]
const FLEET_PRICES := [400, 2200, 16000, 96000]
const ROLES := ["Courier", "Heavy", "Wreck"]
var fleet: Array[String] = []


const PER_FLOOR := 2


func fleet_limit() -> int:
	return mini(8, 2 + 2 * (quota_index / 4))


func active_fleet_size() -> int:
	return mini(level(&"gofer"), fleet_limit())


func sync_fleet() -> void:
	while fleet.size() < level(&"gofer"):
		fleet.append("Courier")


func can_fit(role: String) -> bool:
	if role == "Courier":
		return true
	if role not in ROLES:
		return false
	return quota_index >= {"Heavy": 4, "Wreck": 9}[role]


func refit_price(i: int) -> int:
	return 0 if flags.get("socket.%d" % i, false) else 1200


func fit(i: int, role: String) -> bool:
	if shift_active or i < 0 or i >= fleet.size() or not can_fit(role) or fleet[i] == role:
		return false
	var price := refit_price(i)
	if cash < price:
		return false
	cash -= price
	fleet[i] = role
	flags["socket.%d" % i] = true
	cash_changed.emit(cash, -price)
	if price > 0:
		bump_stat(&"sockets")
	item_bought.emit(&"fleet_refit")
	return true


func _load_fleet(d: Dictionary) -> void:
	if d.has("fleet"):
		sync_fleet()
		for i in mini(fleet.size(), d.fleet.size()):
			if d.fleet[i] == "Warp":
				fleet[i] = "Courier"
				flags["socket.%d" % i] = true
			elif d.fleet[i] in ROLES:
				fleet[i] = d.fleet[i]
		return
	# Keep all old hires, convert each stationary arm to a mobile wrecker
	# and preserve paid sockets on retired warp units.
	var hires := level(&"gofer")
	for key in [&"yard_gofer", &"wash_gofer", &"under_gofer", &"line_gofer"]:
		hires += level(key)
		owned.erase(key)
	var arms := level(&"wash_arm") + level(&"line_arm")
	owned[&"gofer"] = hires + arms
	stats[&"owned.gofer"] = hires + arms
	sync_fleet()
	for i in fleet.size():
		if i >= hires or owns(&"gofer_warp"):
			fleet[i] = "Wreck" if i >= hires else "Courier"
			flags["socket.%d" % i] = true
			stats[&"sockets"] = get_stat(&"sockets") + 1
	for key in [&"wash_arm", &"line_arm", &"gofer_warp"]:
		owned.erase(key)


func reset() -> void:
	fleet.clear()
	cash = 0
	owned = {&"spanner": 1}
	equipped = &"spanner"
	stats = {}
	flags = {}
	quota_index = 0
	play_time = 0.0
	day = 1
	shift_active = false
	shift_time_left = 0.0
	overtime = 0.0
	powerup_time = {}
	powerups_used = {}
	_time_up_fired = false


# --- Cash and shop -----------------------------------------------------------

func add_cash(amount: int) -> void:
	cash += amount
	if amount > 0:
		bump_stat(&"earned", amount)
	cash_changed.emit(cash, amount)


func get_item(id: StringName) -> Resource:
	for t in tools:
		if t.id == id:
			return t
	for u in upgrades:
		if u.id == id:
			return u
	return null


## Items the shop shows right now: unlocked by quota progress and prerequisites.
func shop_items() -> Array[Resource]:
	var items: Array[Resource] = []
	for t in tools:
		if t.price > 0 and quota_unlocks(t.min_quota, t.min_area) and (t.requires == &"" or owns(t.requires)):
			items.append(t)
	for u in upgrades:
		if quota_unlocks(u.min_quota, u.min_area) and (u.requires == &"" or owns(u.requires)):
			items.append(u)
	return items


## Whether quota progress unlocks an item: with no area, `min_quota` is a set index; with an
## area, it counts sets from that area's first one (0 = as soon as the area is reached).
func quota_unlocks(min_quota: int, min_area: String) -> bool:
	if min_area == "":
		return quota_index >= min_quota
	var first := area_first_set(min_area)
	return first >= 0 and quota_index >= first + min_quota


## Index of an area's first quota set, or -1.
func area_first_set(area: String) -> int:
	for i in quota_sets.size():
		if quota_sets[i].get("area", "") == area:
			return i
	return -1


## True once the quota board has reached the area's first set ("" is always reached).
func area_reached(area: String) -> bool:
	if area == "":
		return true
	for i in quota_sets.size():
		if quota_sets[i].get("area", "") == area:
			return quota_index >= i
	return false


func level(id: StringName) -> int:
	return int(owned.get(id, 0))


func owns(id: StringName) -> bool:
	return level(id) >= 1


func max_level(id: StringName) -> int:
	if id == &"gofer":
		return fleet_limit()
	var item := get_item(id)
	return item.max_level if item is UpgradeDef else 1


func is_maxed(id: StringName) -> bool:
	return level(id) >= max_level(id)


## Price of the next level of an item.
func price_of(id: StringName) -> int:
	if id == &"gofer":
		var count := level(id)
		var band := mini(floori(float(count) / PER_FLOOR), FLEET_PRICES.size() - 1)
		return roundi(FLEET_PRICES[band] * pow(1.45, count % PER_FLOOR) / 10.0) * 10
	var item := get_item(id)
	if item is UpgradeDef:
		return item.price_at(level(id))
	return item.price


func can_buy(id: StringName) -> bool:
	var item := get_item(id)
	return item != null and not is_maxed(id) and cash >= price_of(id)


func buy(id: StringName) -> bool:
	if not can_buy(id):
		return false
	var item := get_item(id)
	var cost := price_of(id)
	cash -= cost
	owned[id] = level(id) + 1
	if id == &"gofer":
		sync_fleet()
	cash_changed.emit(cash, -cost)
	bump_stat(StringName("owned." + id), 1)
	if item is ToolDef:
		equip(id)
	item_bought.emit(id)
	Prop.event("bought_" + id)
	return true


## How many parts-slots the player can carry: two hands, four with the sack trolley, six with
## the flatbed cart.
func carry_slots() -> int:
	if owns(&"flatbed_cart"):
		return 6
	return 4 if owns(&"sack_trolley") else 2


# --- Tools ------------------------------------------------------------------

func get_tool(id: StringName = equipped) -> ToolDef:
	for t in tools:
		if t.id == id:
			return t
	return tools[0]


func owned_tools() -> Array[ToolDef]:
	var list: Array[ToolDef] = []
	for t in tools:
		if owns(t.id):
			list.append(t)
	return list


func equip(id: StringName) -> void:
	if owns(id):
		equipped = id
		tool_equipped.emit(get_tool())


func cycle_tool(step: int) -> void:
	var list := owned_tools()
	var i := list.find(get_tool())
	equip(list[wrapi(i + step, 0, list.size())].id)


## Seconds to remove one bolt with the given tool (Coffee speeds it up).
func bolt_time(tool: ToolDef = get_tool()) -> float:
	return BASE_BOLT_TIME / tool.speed / powerup_multiplier(&"coffee") / air_multiplier()


## Air lines speed up every tool: +AIR_STEP per level.
const AIR_STEP := 0.25


func air_multiplier() -> float:
	return 1.0 + AIR_STEP * level(&"air_lines")


# --- Stats and quotas -------------------------------------------------------

func bump_stat(key: StringName, amount: int = 1) -> void:
	stats[key] = stats.get(key, 0) + amount
	stats_changed.emit()
	check_quotas()


func get_stat(key: StringName) -> int:
	return stats.get(key, 0)


func current_quota() -> Dictionary:
	if quota_index < quota_sets.size():
		return quota_sets[quota_index]
	return {}


## A task's current target. Tasks with a "stretch" value move to it the first time the
## original target is reached (Prop's moving goalposts).
func task_target(task: Dictionary) -> int:
	if task.has("stretch") and flags.get(_stretch_key(task), false):
		return int(task.stretch)
	return int(task.target)


## The task's label with {target} filled in, e.g. "Earn $6,000 in the yard".
func task_label(task: Dictionary) -> String:
	return String(task.label).replace("{target}", _thousands(task_target(task)))


func task_progress(task: Dictionary) -> int:
	var progress := get_stat(StringName(task.stat))
	if task.get("lot", false):
		progress -= int(flags.get("start." + task.stat, 0))
	return clampi(progress, 0, task_target(task))


func is_task_done(task: Dictionary) -> bool:
	return task_progress(task) >= task_target(task)


## True while the current lot is waiting for the player to buy this item.
func is_wanted(id: StringName) -> bool:
	return current_quota().get("tasks", []).any(func(t): return t.stat == "owned." + id and not is_task_done(t))


func _stretch_key(task: Dictionary) -> String:
	return "stretched.%s.%s" % [task.stat, int(task.target)]


func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return s + out


## Area id ("workshop", "back_lot") the current quota set belongs to, or "" when all are done.
func current_area() -> String:
	return String(current_quota().get("area", ""))


func check_quotas() -> void:
	var q := current_quota()
	if q.is_empty():
		return
	for t in q.tasks:
		if t.has("stretch") and not flags.get(_stretch_key(t), false) and get_stat(StringName(t.stat)) >= int(t.target):
			flags[_stretch_key(t)] = true
			Prop.event(String(t.get("stretch_event", "stretch")))
	for t in q.tasks:
		if not is_task_done(t):
			quotas_changed.emit()
			return
	var done := quota_index
	quota_index += 1
	# The shell count is cumulative, but special orders only credit the current lot.
	for task in current_quota().get("tasks", []):
		if task.get("lot", false):
			flags["start." + task.stat] = get_stat(StringName(task.stat))
	quota_set_completed.emit(done)
	quotas_changed.emit()
	Prop.event(q.done_event)


func all_quotas_done() -> bool:
	return quota_index >= quota_sets.size()


# --- Shifts -------------------------------------------------------------------------
# A day is one shift. Clock in at the time clock to start it; the timer counts down
# from shift_length(); when it hits zero shift_time_up fires once and overtime starts
# counting, but the shift stays active until clock_out() or fail_shift(). The save file
# is only written between shifts (at clock-out and clock-in), so it always holds the
# end of the previous shift. Failure reloads it and adds a day.

func shift_length() -> float:
	return BASE_SHIFT + SHIFT_PER_LEVEL * level(&"longer_shifts")


func start_shift() -> void:
	if shift_active:
		return
	if autosave_enabled:
		save_game()  # purchases made between shifts are kept even if this shift fails
	shift_active = true
	shift_time_left = shift_length()
	overtime = 0.0
	_time_up_fired = false
	powerups_used.clear()
	powerup_time.clear()
	_shift_start_stats = {"earned": get_stat(&"earned"), "delivered": get_stat(&"delivered"),
		"crushed": get_stat(&"crushed")}
	shift_started.emit(day)


## Advances the shift clock and powerups. Called from _process; tests call it directly.
func tick_shift(delta: float) -> void:
	if not shift_active:
		return
	for id in powerup_time.keys():
		powerup_time[id] -= delta
		if powerup_time[id] <= 0.0:
			powerup_time.erase(id)
			powerup_ended.emit(id)
	if shift_time_left > 0.0:
		shift_time_left = maxf(shift_time_left - delta, 0.0)
	else:
		overtime += delta
	if shift_time_left <= 0.0 and not _time_up_fired:
		_time_up_fired = true
		shift_time_up.emit(day)
		Prop.event_random("time_up")


func is_time_up() -> bool:
	return shift_active and shift_time_left <= 0.0


## Ends the shift (on time, early, or in overtime), counts the day and saves.
func clock_out() -> Dictionary:
	if not shift_active:
		return {}
	shift_active = false
	powerup_time.clear()
	var summary := {
		"day": day,
		"earned": get_stat(&"earned") - int(_shift_start_stats.get("earned", 0)),
		"delivered": get_stat(&"delivered") - int(_shift_start_stats.get("delivered", 0)),
		"crushed": get_stat(&"crushed") - int(_shift_start_stats.get("crushed", 0)),
		"overtime": overtime,
		"early": shift_time_left > 0.0,
	}
	var finished := day
	day += 1
	bump_stat(&"days_worked")
	clocked_out.emit(finished, summary)
	if autosave_enabled:
		save_game()
	return summary


## Fails the current shift: nothing is saved, and after failure_reload_delay seconds the
## game reloads the end-of-previous-shift save with one more day on the counter.
func fail_shift(reason: String) -> void:
	if not shift_active:
		return
	shift_active = false
	powerup_time.clear()
	shift_failed.emit(day, reason)
	if failure_reload_delay >= 0.0:
		get_tree().create_timer(failure_reload_delay).timeout.connect(reload_after_failure)


## Rewrites the save's day counter (+1 for the lost day) and reloads the scene from it.
func reload_after_failure(path: String = SAVE_PATH) -> void:
	var lost_day := day
	var d := {}
	if FileAccess.file_exists(path):
		var original := FileAccess.get_file_as_string(path)
		var parsed = JSON.parse_string(original)
		if typeof(parsed) == TYPE_DICTIONARY:
			d = parsed
	d["day"] = maxi(int(d.get("day", 1)), lost_day) + 1
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d, "\t"))
		f.close()
	Prop.clear()
	if is_inside_tree() and get_tree().current_scene and get_tree().current_scene.is_in_group(&"world"):
		get_tree().reload_current_scene()


# --- Powerups ---------------------------------------------------------------------

func get_powerup(id: StringName) -> PowerupDef:
	for p in powerups:
		if p.id == id:
			return p
	return null


func powerup_duration(id: StringName) -> float:
	return get_powerup(id).duration(level(StringName(String(id) + "_duration")))


func powerup_strength(id: StringName) -> float:
	return get_powerup(id).strength(level(StringName(String(id) + "_strength")))


## Multiplier for an effect: the powerup's strength while active, else 1.
func powerup_multiplier(id: StringName) -> float:
	return powerup_strength(id) if powerup_time.has(id) else 1.0


## True while any powerup is running. Area rules and detours hold off until it's over, so a
## powerup isn't spent dodging the crane or lost in a hallway.
func any_powerup_active() -> bool:
	return not powerup_time.is_empty()


func can_use_powerup(id: StringName) -> bool:
	return shift_active and owns(id) and not powerups_used.has(id) and get_powerup(id) != null


func use_powerup(id: StringName) -> bool:
	if not can_use_powerup(id):
		return false
	powerups_used[id] = true
	powerup_time[id] = powerup_duration(id)
	powerup_used.emit(id)
	Prop.event("used_" + id)
	return true


# --- Saving -----------------------------------------------------------------

func to_dict() -> Dictionary:
	var d := {
		"version": SAVE_VERSION,
		"fleet": fleet.duplicate(),
		"cash": cash,
		"owned": _string_keys(owned),
		"equipped": String(equipped),
		"stats": stats.duplicate(),
		"flags": flags.duplicate(),
		"quota_index": quota_index,
		"play_time": play_time,
		"day": day,
	}
	var world := get_tree().get_first_node_in_group(&"world") if is_inside_tree() else null
	if world and world.has_method("get_save_state"):
		d["world"] = world.get_save_state()
	return d


func from_dict(d: Dictionary) -> void:
	reset()
	cash = int(d.get("cash", 0))
	var o = d.get("owned", [])
	if o is Array:  # save version 1 stored a list of ids
		for k in o:
			owned[StringName(k)] = 1
	else:
		for k in o:
			owned[StringName(k)] = int(o[k])
	equipped = StringName(d.get("equipped", "spanner"))
	for k in d.get("stats", {}):
		stats[StringName(k)] = int(d.stats[k])
	flags = d.get("flags", {}).duplicate()
	_load_fleet(d)
	quota_index = int(d.get("quota_index", 0))
	play_time = float(d.get("play_time", 0.0))
	day = int(d.get("day", 1))
	cash_changed.emit(cash, 0)
	tool_equipped.emit(get_tool())
	quotas_changed.emit()


func _string_keys(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		out[String(k)] = d[k]
	return out


func save_game(path: String = SAVE_PATH) -> bool:
	if shift_active and path == SAVE_PATH:
		push_warning("Not saving mid-shift: the save always holds the end of the last shift.")
		return false
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("Could not save to %s" % path)
		return false
	f.store_string(JSON.stringify(to_dict(), "\t"))
	return true


func has_save(path: String = SAVE_PATH) -> bool:
	return FileAccess.file_exists(path)


## Loads the save into this node and returns it (including any "world" section), or {} if none.
func load_game(path: String = SAVE_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var original := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(original)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Save file is unreadable; starting fresh.")
		return {}
	if path == SAVE_PATH and not parsed.has("fleet") and not FileAccess.file_exists("user://save.pre-fleet.json"):
		var backup := FileAccess.open("user://save.pre-fleet.json", FileAccess.WRITE)
		if backup:
			backup.store_string(original)
			backup.close()
		else:
			push_warning("Could not back up pre-fleet save.")
	from_dict(parsed)
	return parsed


func delete_save(path: String = SAVE_PATH) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
