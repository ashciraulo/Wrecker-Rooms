class_name Undercroft
extends WreckArea
## Area 4: the Undercroft. An underground car park that keeps going, under sodium lights
## that fail in sections. Reached by the stairs under the Wash Bay once the Undercroft key is
## bought. See UndercroftLayout for the plan.
##
## What's special here:
##   - light: every point is lit or dark (is_dark_point). The hub never fails; section A's
##     bank can be switched off by TorchRule; B and the Deep are dark apart from two lit
##     pillars with chargers. The torch (UndercroftTorch) runs on battery in the dark.
##   - cars come up on lifts in each bay; the "Car lift line" upgrade halves the wait
##   - the ramp off the east wall goes down forever (_update_ramp): the level signs count up
##   - the payslip: at clock-out Prop docks your breaks (time at chargers) and the parts the
##     Auditor scattered, capped at PAYSLIP_CAP of what you earned down here that shift

const ORIGIN := Vector3(300, 0, 0)
## Cars down here, with weights. The dark end gets more utes (worth more).
const CAR_MIX_LIT := {&"old_saloon": 0.7, &"old_ute": 0.3}
const CAR_MIX_DARK := {&"old_saloon": 0.4, &"old_ute": 0.6}
const CAR_COLORS := [Color(0.36, 0.3, 0.22), Color(0.45, 0.42, 0.3), Color(0.3, 0.33, 0.3), Color(0.5, 0.44, 0.36),
	Color(0.28, 0.24, 0.26), Color(0.55, 0.5, 0.4), Color(0.22, 0.26, 0.32), Color(0.48, 0.2, 0.14)]
## Payslip: dollars docked per second of charging and per scattered part; never more than
## PAYSLIP_CAP of the shift's Undercroft earnings.
const BREAK_RATE := 1000.0
const SCATTER_FINE := 5000.0
const PAYSLIP_CAP := 0.08
## Where the entry door stands when the Wash Bay doesn't offer a spot (Workshop space): a
## temporary hook until the Wash Bay is in. See _build_entry_door.
const FALLBACK_DOOR := Vector3(9.97, 0, -5.5)
## The door on to the Assembly, at the far end of the Deep (Assembly builds it).
const ASSEMBLY_DOOR := Vector3(29.84, 0, 13.4)
## Grade: crush the colour towards sodium orange and black.
const GRADE := {"shadow_tone": Vector3(0.75, 0.62, 0.5), "highlight_tone": Vector3(1.05, 0.9, 0.7),
	"saturation": 0.8, "contrast": 1.12}

var layout: UndercroftLayout
var torch: UndercroftTorch
var entry_door: AreaDoor
var ramp_loops := 0
var _section_tweens: Dictionary = {}
var _shift_earned_start := 0


func _init() -> void:
	area_id = &"undercroft"
	display_name = "Undercroft"
	stat_prefix = "under"
	origin = ORIGIN
	extent = UndercroftLayout.HALF
	key_id = &"undercroft_key"
	car_mix = CAR_MIX_LIT
	car_colors = CAR_COLORS
	respawn_delay_base = 10.0
	respawn_upgrade = &"lift_line"
	gofer_upgrade = &"under_gofer"
	arrive_pos = UndercroftLayout.ARRIVE
	arrive_yaw = PI
	grade = GRADE
	for sz in [-1.0, 1.0]:
		for x in UndercroftLayout.BAY_X:
			bays.append({"pos": Vector3(x, 0, sz * UndercroftLayout.ROW_Z), "yaw": -sz * PI / 2})


func _make_environment() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.0, 0.0, 0.0)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.42, 0.3)
	e.ambient_light_energy = 0.06
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 1.1
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_light_color = Color(0.0, 0.0, 0.0)
	e.fog_density = 1.0
	e.fog_depth_begin = 6.0
	e.fog_depth_end = 30.0
	e.fog_depth_curve = 1.4
	return e


func _build() -> void:
	layout = UndercroftLayout.new(self)
	layout.build()
	layout.number_ramp(2)
	add_hub(UndercroftLayout.HUB_CHUTE, 0.0)
	_light_hub_props()
	# The Auditor's note down here: pinned by the mattress at the dark end of the Deep.
	AuditorClue.place(self, "undercroft", "They docked me for every second at the chargers, so I stopped charging. The torch died on P4. In the dark I could still hear the clock ticking upstairs. Follow the ticking. Punch out and walk. R.",
		Vector3(25.9, 1.25, -16.96), 0.0)
	torch = UndercroftTorch.new()
	torch.area = self
	add_child(torch)
	GameState.shift_started.connect(func(_d): _shift_earned_start = GameState.get_stat(&"under_earned"))
	GameState.clocked_out.connect(_on_clocked_out)
	_late_setup.call_deferred()


## Things that need the player and the other areas, which exist only once the Workshop has
## finished building.
func _late_setup() -> void:
	if workshop and workshop.player:
		torch.attach(workshop.player)
	_build_entry_door()


func _physics_process(_delta: float) -> void:
	if player_inside:
		_update_ramp()
		_reset_ramp_signs()


func _light_hub_props() -> void:
	# The catalogue and clock sit under the hub lamps; a sign over the Chute.
	Greybox.label(self, "STAFF  P1", UndercroftLayout.HUB_CHUTE + Vector3(0, 2.75, -0.6), 0.008, Color(0.95, 0.6, 0.2), 64)


## The door down to the car park. It belongs in the Wash Bay (under the drain grate); until
## the Wash Bay is in, it stands in the Workshop's east wall. To rewire: the Wash Bay area
## implements undercroft_door_spot() -> Transform3D (area space, door facing +Z).
func _build_entry_door() -> void:
	if entry_door:
		return
	var host: Node3D = workshop
	var xf := Transform3D(Basis(Vector3.UP, -PI / 2), FALLBACK_DOOR)
	var wash := workshop.get_area(&"wash_bay")
	if wash and wash.has_method(&"undercroft_door_spot"):
		host = wash
		xf = wash.undercroft_door_spot()
	entry_door = AreaDoor.new()
	entry_door.name = "UndercroftDoor"
	entry_door.workshop = workshop
	entry_door.key_id = key_id
	entry_door.label_text = "STAIRS  P1"
	entry_door.prompt_text = "[E] Down to the Undercroft"
	entry_door.locked_text = "Locked. STAFF ONLY."
	entry_door.leaf_color = Color(0.5, 0.42, 0.3)
	entry_door.arrive_event = "enter_undercroft"
	entry_door.target_pos = to_global(arrive_pos)
	entry_door.target_yaw = arrive_yaw
	host.add_child(entry_door)
	entry_door.transform = xf
	# The way back up: a door at the foot of the stairwell, to just in front of the entry door.
	var back := AreaDoor.new()
	back.name = "StairsUp"
	back.workshop = workshop
	back.label_text = "STAIRS  UP"
	back.prompt_text = "[E] Back up the stairs"
	back.leaf_color = Color(0.5, 0.42, 0.3)
	back.target_pos = entry_door.global_transform * Vector3(0, 0.05, 1.2)
	back.target_yaw = entry_door.global_rotation.y
	add_child(back)
	back.position = UndercroftLayout.STAIRS + Vector3(0, 0, -1.2)


## New cars come up on the bay's lift: the floor plate rises with the car.
func _arrive(car: Car, bay: int) -> void:
	var y := car.position.y
	car.position.y = y - 1.8
	var tw := car.create_tween()
	tw.tween_interval(0.4)
	tw.tween_property(car, "position:y", y, 2.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	Sfx.play_3d(&"car_rise", car.global_position, -4.0, 0.75, 0.05)
	Sfx.play_3d(&"building_creak", car.global_position + Vector3.UP, -8.0, 0.6, 0.1)
	if player_inside and not GameState.flags.get("said.first_under_car", false):
		Prop.event("first_under_car")


## Bays in the dark get more of the older utes.
func spawn_car(bay: int, kind: StringName = &"", removed: Array = [], color: Variant = null, animate: bool = true) -> Car:
	if kind == &"":
		car_mix = CAR_MIX_DARK if bays[bay].pos.x > 3.75 else CAR_MIX_LIT
	return super(bay, kind, removed, color, animate)


func _on_player_inside(inside: bool) -> void:
	# Between shifts nothing is at stake: leaving tops the torch up.
	if not inside and not GameState.shift_active:
		torch.refill()


func _on_part_consumed(part: Part, value: int) -> void:
	super(part, value)
	if part.def.category == &"belongings":
		Prop.event("first_belongings")


## Routing in the car park: out of the bay row to the aisle's centre line (between the
## pillars), along it, then into the destination's row.
func gofer_route(from: Vector3, dest: Vector3) -> Array[Vector3]:
	var a := to_local(from)
	var d := to_local(dest)
	var pts: Array[Vector3] = []
	if absf(a.z) > 5.5:
		var ax := _lane_x(a.x)
		if absf(ax - a.x) > 0.3:
			pts.append(Vector3(ax, 0, a.z))
		pts.append(Vector3(ax, 0, 0))
	elif absf(a.z) > 1.5:
		pts.append(Vector3(a.x, 0, 0))
	if absf(d.z) > 5.5:
		var dx := _lane_x(d.x)
		pts.append(Vector3(dx, 0, 0))
		pts.append(Vector3(dx, 0, d.z))
	elif absf(d.z) > 1.5:
		pts.append(Vector3(d.x, 0, 0))
	pts.append(Vector3(d.x, 0, d.z))
	var out: Array[Vector3] = []
	for p in pts:
		out.append(to_global(p) * Vector3(1, 0, 1))
	return out


## An x on the line through the nearest gap between pillars, so a Gofer never clips one.
func _lane_x(x: float) -> float:
	var best: float = UndercroftLayout.BAY_X[0]
	for bx in UndercroftLayout.BAY_X + [-22.5]:
		if absf(bx - x) < absf(best - x):
			best = bx
	return clampf(x, best - 2.6, best + 2.6)


func _save_extra() -> Dictionary:
	return {"ramp_loops": int(GameState.get_stat(&"ramp_loops"))}


## Index of this area's first quota set in GameState.quota_sets (or -1).
func first_quota_index() -> int:
	for i in GameState.quota_sets.size():
		if GameState.quota_sets[i].get("area", "") == "undercroft":
			return i
	return -1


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
	var player := workshop.player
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
	var player := workshop.player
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
