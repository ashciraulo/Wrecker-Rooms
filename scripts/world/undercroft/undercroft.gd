class_name Undercroft
extends Node3D
## Area 4: the Undercroft. An underground car park that keeps going, under sodium lights
## that fail in sections. Reached by the stairs under the Wash Bay's drain grate once the
## Undercroft key is bought. See UndercroftLayout for the plan.
##
## What's special here:
##   - light: every point is lit or dark (is_dark_point). The hub never fails; section A's
##     bank can be switched off by TorchRule; B and the Deep are dark apart from two lit
##     pillars with chargers. The torch (UndercroftTorch) runs on battery in the dark.
##   - cars come up on lifts in each bay; the "Car lift line" upgrade halves the wait
##   - the ramp off the east wall goes down forever (_update_ramp): the level signs count up
##   - the payslip: at clock-out Prop docks your breaks (time at chargers) and the parts the
##     Auditor scattered, capped at PAYSLIP_CAP of what you earned down here that shift

signal player_entered
signal player_left

const ORIGIN := Vector3(300, 0, 0)
const BAYS_PER_ROW := 6
const RESPAWN_DELAY := 10.0
## Cars down here, with weights, per section: the dark end gets more utes (worth more).
const CAR_MIX_LIT := {&"old_saloon": 0.7, &"old_ute": 0.3}
const CAR_MIX_DARK := {&"old_saloon": 0.4, &"old_ute": 0.6}
const CAR_COLORS := [Color(0.36, 0.3, 0.22), Color(0.45, 0.42, 0.3), Color(0.3, 0.33, 0.3), Color(0.5, 0.44, 0.36),
	Color(0.28, 0.24, 0.26), Color(0.55, 0.5, 0.4), Color(0.22, 0.26, 0.32), Color(0.48, 0.2, 0.14)]
## Payslip: dollars docked per second of charging, and per scattered part, as a fraction of
## an average part's value; never more than PAYSLIP_CAP of the shift's Undercroft earnings.
const BREAK_RATE := 60.0
const SCATTER_FINE := 900.0
const PAYSLIP_CAP := 0.08

var layout: UndercroftLayout
var torch: UndercroftTorch
var player: Node3D
var cars: Array = []
var env: Environment
var player_inside := false
var ramp_loops := 0
var _section_tweens: Dictionary = {}
var _shift_earned_start := 0
var _rng := RandomNumberGenerator.new()


func _build_undercroft() -> void:
	_rng.seed = 9031
	layout = UndercroftLayout.new(self)
	layout.build()
	layout.number_ramp(2)
	cars.resize(2 * BAYS_PER_ROW)
	torch = UndercroftTorch.new()
	torch.area = self
	add_child(torch)
	GameState.shift_started.connect(func(_d): _shift_earned_start = GameState.get_stat(&"under_earned"))
	GameState.clocked_out.connect(_on_clocked_out)


# --- Where things are -----------------------------------------------------------------------

## True if a world position is inside the car park or on the ramp.
func owns_point(pos: Vector3) -> bool:
	var l := to_local(pos)
	if absf(l.z) <= UndercroftLayout.HALF.y and absf(l.x) <= UndercroftLayout.HALF.x:
		return true
	return _on_ramp(l)


func _on_ramp(l: Vector3) -> bool:
	return l.x > UndercroftLayout.HALF.x - 0.5 and l.x < UndercroftLayout.RAMP_X0 + UndercroftLayout.RAMP_LEN and absf(l.z) <= UndercroftLayout.RAMP_W / 2 + 0.5


## The section id at a world position ("hub", "a", "b", "deep", or a lit pillar), or "" on
## the ramp / outside. Lit pillars win over the section round them.
func section_at(pos: Vector3) -> String:
	var l := to_local(pos)
	var p := Vector2(l.x, l.z)
	for id in UndercroftLayout.SECTIONS:
		var s: Dictionary = UndercroftLayout.SECTIONS[id]
		if s.has("circle") and p.distance_to(Vector2(s.circle.x, s.circle.y)) <= s.circle.z:
			return id
	for id in UndercroftLayout.SECTIONS:
		var s: Dictionary = UndercroftLayout.SECTIONS[id]
		if s.has("rect") and (s.rect as Rect2).has_point(p):
			return id
	return ""


## True if a section has lamps and they're on right now.
func is_section_on(id: String) -> bool:
	if not layout.section_nodes.has(id):
		return false
	var lights: Array = layout.section_nodes[id].lights
	if lights.is_empty():
		return false
	for l in lights:
		if is_instance_valid(l) and l.visible:
			return true
	return false


## True if the position is in the Undercroft and no working lamp covers it.
func is_dark_point(pos: Vector3) -> bool:
	if not owns_point(pos):
		return false
	var l := to_local(pos)
	var p := Vector2(l.x, l.z)
	for id in UndercroftLayout.SECTIONS:
		if not is_section_on(id):
			continue
		var s: Dictionary = UndercroftLayout.SECTIONS[id]
		if s.has("circle") and p.distance_to(Vector2(s.circle.x, s.circle.y)) <= s.circle.z:
			return false
		if s.has("rect") and (s.rect as Rect2).has_point(p) and not _on_ramp(l):
			return false
	return true


## True if the position is close enough to a working charger to top up the torch.
func charger_near(pos: Vector3) -> bool:
	for c in layout.chargers:
		var d := Vector2(c.global_position.x - pos.x, c.global_position.z - pos.z).length()
		if d <= 1.5 and not is_dark_point(c.global_position):
			return true
	return false


# --- Sections failing ----------------------------------------------------------------------

## Lit sections TorchRule may switch off right now.
func failable_sections() -> Array:
	var out := []
	for id in UndercroftLayout.SECTIONS:
		if UndercroftLayout.SECTIONS[id].fails and is_section_on(id):
			out.append(id)
	return out


## The section's lamps buzz and stutter for `warn` seconds, then go out.
func fail_section(id: String, warn: float) -> void:
	_kill_section_tween(id)
	var lights: Array = layout.section_nodes[id].lights
	var tw := create_tween()
	_section_tweens[id] = tw
	var t := 0.0
	if not lights.is_empty():
		Sfx.play_3d(&"building_creak", lights[0].global_position, -4.0, 1.6, 0.1)
	while t < warn:
		var off := _rng.randf_range(0.05, 0.2)
		var on := _rng.randf_range(0.08, 0.5) * (1.0 - t / warn) + 0.03
		tw.tween_callback(_set_section.bind(id, false, false))
		tw.tween_interval(off)
		tw.tween_callback(_set_section.bind(id, true, false))
		tw.tween_interval(on)
		t += off + on
	tw.tween_callback(func():
		_set_section(id, false, true))


func restore_section(id: String) -> void:
	_kill_section_tween(id)
	var lights: Array = layout.section_nodes[id].lights
	var tw := create_tween()
	_section_tweens[id] = tw
	for i in lights.size():
		tw.tween_interval(0.25)
		tw.tween_callback(func():
			var l: Light3D = lights[i]
			_set_light(l, true)
			Sfx.play_3d(&"pipe_tick", l.global_position, -8.0, 1.3, 0.2))


## A quick stutter that leaves the section as it was.
func stutter_section(id: String, seconds: float) -> void:
	if not is_section_on(id) or _section_tweens.has(id) and (_section_tweens[id] as Tween).is_valid():
		return
	var tw := create_tween()
	var t := 0.0
	while t < seconds:
		var off := _rng.randf_range(0.04, 0.16)
		var on := _rng.randf_range(0.04, 0.25)
		tw.tween_callback(_dim_section.bind(id, 0.1))
		tw.tween_interval(off)
		tw.tween_callback(_dim_section.bind(id, 1.0))
		tw.tween_interval(on)
		t += off + on


func _dim_section(id: String, f: float) -> void:
	for l in layout.section_nodes[id].lights:
		if is_instance_valid(l):
			l.light_energy = float(l.get_meta(&"base_energy", 1.0)) * f


func _set_section(id: String, on: bool, clunk: bool) -> void:
	for l in layout.section_nodes[id].lights:
		_set_light(l, on)
	if clunk and not layout.section_nodes[id].lights.is_empty():
		Sfx.play_3d(&"clunk", layout.section_nodes[id].lights[0].global_position, 2.0, 0.55, 0.0)


func _set_light(l: Light3D, on: bool) -> void:
	if not is_instance_valid(l):
		return
	l.visible = on
	for m in l.get_meta(&"fixture_meshes", []):
		if is_instance_valid(m):
			if not m.has_meta(&"lit_material"):
				m.set_meta(&"lit_material", m.material_override)
			m.material_override = m.get_meta(&"lit_material") if on else layout.mat("lamp_dead")


func _kill_section_tween(id: String) -> void:
	if _section_tweens.has(id):
		var tw: Tween = _section_tweens[id]
		if tw.is_valid():
			tw.kill()
		_section_tweens.erase(id)


# --- The ramp that keeps going down ----------------------------------------------------------

## Past LOOP_AT on the ramp, the player is moved back up a whole number of periods: the
## corridor looks the same, but the level signs now count further down.
func _update_ramp() -> void:
	if player == null:
		return
	var l := to_local(player.global_position)
	if not _on_ramp(l) or l.x < UndercroftLayout.RAMP_X0 + UndercroftLayout.LOOP_AT:
		return
	var shift := UndercroftLayout.LOOP_SHIFT
	player.global_position += global_basis * Vector3(-shift, shift * UndercroftLayout.RAMP_SLOPE, 0)
	ramp_loops += 1
	layout.number_ramp(2 + ramp_loops * int(shift / UndercroftLayout.RAMP_PERIOD))
	GameState.bump_stat(&"ramp_loops")
	if ramp_loops == 1:
		Prop.event("level_loop")
	elif ramp_loops == 3:
		Prop.event("level_loop_again")


## Back at the top, the signs go back to normal (so the next walk down starts at P2 again).
func _reset_ramp_signs() -> void:
	if ramp_loops > 0 and player and to_local(player.global_position).x < UndercroftLayout.HALF.x - 2.0:
		ramp_loops = 0
		layout.number_ramp(2)


# --- The payslip ------------------------------------------------------------------------------

## What Prop docks for this shift: breaks (charging time) and scattered parts, capped.
func payslip(break_seconds: float, scattered: int, earned: int) -> int:
	var raw := int(round(break_seconds * BREAK_RATE + scattered * SCATTER_FINE))
	return mini(raw, int(earned * PAYSLIP_CAP))


func _on_clocked_out(_day: int, _summary: Dictionary) -> void:
	var earned := GameState.get_stat(&"under_earned") - _shift_earned_start
	if earned <= 0 or not GameState.owns(&"undercroft_key"):
		return
	var h := get_parent().get_node_or_null("UndercroftHorror")
	var scattered: int = h.scattered if h else 0
	var amount := payslip(torch.break_time, scattered, earned)
	if amount <= 0:
		return
	GameState.add_cash(-amount)
	GameState.bump_stat(&"under_docked", amount)
	var key := "payslip_scatter" if scattered > 0 else "payslip"
	if Prop.lines.has(key):
		var line: String = Prop.lines[key][0]
		Prop.say(line.replace("{seconds}", str(int(torch.break_time))).replace("{parts}", str(scattered)).replace("{amount}", GameState._thousands(amount)))
