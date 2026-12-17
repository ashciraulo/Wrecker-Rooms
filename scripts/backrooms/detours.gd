class_name Detours
extends Node3D
## Sometimes the way to an area isn't the way to the area. Every Passage (the short hallway
## between the Workshop and an area) asks this node at its seam whether to send the player
## somewhere else first. When it does, the lights stutter and the player is in a long,
## winding yellow hallway instead: corners, dead-end side turns, exit signs that point the
## wrong way, and fire doors at the far end. Through those doors they come out on the far
## side of the passage's seam, where they were going all along.
##
## Rules: from day FIRST_DAY, only after the player has used that passage normally
## MIN_CROSSINGS times, at most once every COOLDOWN seconds, never with under MIN_TIME_LEFT
## on the shift clock or while a threat is live. The first one that can happen does;
## after that it's CHANCE per crossing.
##
## Passage API used (hub thread): passage.detour_provider (Callable(passage, player,
## toward_area) -> bool, return true to take the player), passage.seam_transform(toward_area)
## -> Transform3D, passage.finish_detour(player, toward_area). Workshop.passages holds them.

signal detour_started
signal detour_finished

const FIRST_DAY := 2
const CHANCE := 0.2
const COOLDOWN := 300.0
const MIN_CROSSINGS := 2
const MIN_TIME_LEFT := 90.0
## Where the hallway is built: well under the Workshop.
const ORIGIN := Vector3(0, -150, 0)
const CELL := 3.0
const HEIGHT := 2.6
const PATH_CELLS := Vector2i(16, 22)
## How close to the far doors counts as going through them.
const EXIT_REACH := 1.4

var workshop: Node3D
var active := false
var hallway: Node3D
var cells: Array = []
var exit_pos := Vector3.ZERO
var passage: Object
var toward_area := true
var crossings: Dictionary = {}
var _last := -INF
var _flash: ColorRect
var _rng := RandomNumberGenerator.new()


func _init(p_workshop: Node3D = null) -> void:
	workshop = p_workshop
	name = "Detours"


func _ready() -> void:
	_rng.randomize()
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)
	_flash = ColorRect.new()
	_flash.color = Color(0, 0, 0, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_flash)
	hook_passages.call_deferred()


## Becomes the detour provider of every passage the Workshop has. Safe to call again.
func hook_passages() -> void:
	if workshop == null or not ("passages" in workshop):
		return
	for p in workshop.passages.values():
		if p != null and "detour_provider" in p:
			p.detour_provider = provide


## Called by a passage at its seam. Returns true if the player is now in a detour.
func provide(p_passage: Object, player: Node3D, p_toward_area: bool) -> bool:
	var key := p_passage.get_instance_id()
	crossings[key] = crossings.get(key, 0) + 1
	if not should_detour(crossings[key]):
		return false
	start(p_passage, player, p_toward_area)
	return true


func should_detour(count: int) -> bool:
	if active or GameState.day < FIRST_DAY or not GameState.shift_active or GameState.shift_time_left < MIN_TIME_LEFT:
		return false
	if count <= MIN_CROSSINGS or _now() - _last < COOLDOWN:
		return false
	var dir := HorrorDirector.find(get_tree())
	if dir and not dir.threats.is_empty():
		return false
	if not GameState.flags.get("detour_seen", false):
		return true
	return _rng.randf() < CHANCE


## Builds a fresh hallway and moves the player into it, keeping where they were relative
## to the seam (so they're mid-stride, facing the same way down the corridor).
func start(p_passage: Object, player: Node3D, p_toward_area: bool) -> void:
	passage = p_passage
	toward_area = p_toward_area
	active = true
	_last = _now()
	GameState.flags["detour_seen"] = true
	build(_rng)
	var start_xf := Transform3D(Basis.IDENTITY, hallway.global_position + Vector3(0, 0, 0.6))
	var rel := Transform3D.IDENTITY
	if passage and passage.has_method(&"seam_transform"):
		var seam: Transform3D = passage.seam_transform(toward_area)
		rel = seam.affine_inverse() * player.global_transform
		rel.origin.z = clampf(rel.origin.z, -0.5, 0.5)
		rel.origin.x = clampf(rel.origin.x, -1.0, 1.0)
		rel.origin.y = 0.05
	var to := start_xf * rel
	_stutter()
	player.global_position = to.origin
	player.rotation.y = to.basis.get_euler().y
	if workshop.has_method(&"sync_areas"):
		workshop.sync_areas()
	detour_started.emit()
	if not Prop.is_speaking():
		if not Prop.event("detour_first"):
			if _rng.randf() < 0.5:
				Prop.event_random("detour_again")


func _process(_delta: float) -> void:
	if not active:
		return
	var p: Node3D = workshop.player if "player" in workshop else null
	if p == null:
		return
	var reached := Vector2(p.global_position.x - exit_pos.x, p.global_position.z - exit_pos.z).length() < EXIT_REACH
	# The Overtime doesn't wait: the hallway lets go when the shift's out of time.
	if reached or GameState.shift_time_left <= 0.0 or not GameState.shift_active:
		finish(p)


func finish(player: Node3D) -> void:
	if not active:
		return
	active = false
	_stutter()
	if passage and is_instance_valid(passage) and passage.has_method(&"finish_detour"):
		passage.finish_detour(player, toward_area)
	elif passage and is_instance_valid(passage) and passage.has_method(&"seam_transform"):
		var seam: Transform3D = passage.seam_transform(toward_area)
		player.global_position = seam.origin
		player.rotation.y = seam.basis.get_euler().y
	Sfx.play_3d(&"door_rattle", player.global_position, -4.0, 1.0)
	if workshop.has_method(&"sync_areas"):
		workshop.sync_areas()
	if hallway:
		hallway.queue_free()
		hallway = null
	detour_finished.emit()


func _stutter() -> void:
	_flash.color.a = 1.0
	var tw := create_tween()
	tw.tween_interval(0.08)
	tw.tween_property(_flash, "color:a", 0.0, 0.25)
	Sfx.play_2d(&"pipe_tick", -6.0, 0.7)


# --- The hallway ------------------------------------------------------------------------------

## Lays out a winding corridor from (0, 0) heading -Z, with dead-end side turns.
## Returns the cells; the last path cell is the exit, exit_dir which way its doors face.
static func layout(rng: RandomNumberGenerator, length: int) -> Dictionary:
	var path: Array = [Vector2i(0, 0), Vector2i(0, -1)]
	var has := {Vector2i(0, 0): true, Vector2i(0, -1): true}
	var dir := Vector2i(0, -1)
	var run := 1
	var tries := 0
	while path.size() < length and tries < 2000:
		tries += 1
		var d := dir
		# Straight runs of 1-3 cells, then a turn.
		if run >= rng.randi_range(1, 3):
			d = Vector2i(dir.y, -dir.x) if rng.randf() < 0.5 else Vector2i(-dir.y, dir.x)
		var c: Vector2i = path[path.size() - 1] + d
		if has.has(c) or not _only_touches(has, c, path[path.size() - 1]):
			if tries % 50 == 0 and path.size() > 3:
				# Boxed in: back up a few cells and try again.
				for i in 2:
					has.erase(path.pop_back())
				dir = path[path.size() - 1] - path[path.size() - 2]
				run = 0
			continue
		run = run + 1 if d == dir else 1
		dir = d
		path.append(c)
		has[c] = true
	var tip: Vector2i = path[path.size() - 1]
	# Side turns that go nowhere, never next to the exit.
	var all: Array = path.duplicate()
	for i in rng.randi_range(2, 3):
		var from: Vector2i = path[rng.randi_range(2, maxi(path.size() - 4, 2))]
		var d: Vector2i = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)][rng.randi() % 4]
		var stub: Array = []
		var c: Vector2i = from
		for k in rng.randi_range(1, 2):
			c = c + d
			var prev: Vector2i = from if stub.is_empty() else stub[stub.size() - 1]
			if has.has(c) or not _only_touches(has, c, prev) or (c - tip).length() < 2.5:
				break
			stub.append(c)
			has[c] = true
		all.append_array(stub)
	# The exit stays last.
	all.erase(tip)
	all.append(tip)
	return {"cells": all, "exit_dir": dir, "path": path}


static func _only_touches(has: Dictionary, c: Vector2i, allowed: Vector2i) -> bool:
	for n in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if c + n != allowed and has.has(c + n):
			return false
	return true


func build(rng: RandomNumberGenerator) -> void:
	if hallway:
		hallway.queue_free()
	hallway = Node3D.new()
	hallway.name = "DetourHallway"
	add_child(hallway)
	hallway.global_position = ORIGIN
	var l := layout(rng, rng.randi_range(PATH_CELLS.x, PATH_CELLS.y))
	cells = l.cells
	var lights := BackroomsKit.build_cells(hallway, cells, CELL, HEIGHT, {}, 2, 0.9)
	for li in lights:
		if rng.randf() < 0.2:
			li.light_energy = 0.0
			var panel: MeshInstance3D = li.get_meta(&"panel", null)
			if panel:
				panel.material_override = BackroomsKit.mat("panel_dead")
	# Behind the player: the door they came through, shut.
	BackroomsKit.fire_doors(hallway, Vector3(0, 0, CELL * 0.5 - 0.02), 1.8, 2.2).rotation.y = PI
	# The way out: fire doors under an exit sign in the far wall of the last cell.
	var tip: Vector2i = cells[cells.size() - 1]
	var d: Vector2i = l.exit_dir
	var centre := Vector3(tip.x * CELL, 0, tip.y * CELL)
	var door_pos := centre + Vector3(d.x, 0, d.y) * (CELL * 0.5 - 0.02)
	var yaw := atan2(-d.x, -d.y)
	var doors := BackroomsKit.fire_doors(hallway, door_pos, 1.8, 2.2)
	doors.rotation.y = yaw
	BackroomsKit.exit_sign(doors, Vector3(0, 2.3, 0.12))
	exit_pos = hallway.to_global(door_pos - Vector3(d.x, 0, d.y) * 0.3)
	# Exit signs at a few corners, pointing every which way.
	var path: Array = l.path
	for i in range(2, path.size() - 2, 4):
		var c: Vector2i = path[i]
		BackroomsKit.exit_sign(hallway, Vector3(c.x * CELL, HEIGHT - 0.7, c.y * CELL), rng.randi_range(0, 3) * PI / 2)
	var hum := Sfx.make_loop_3d(&"amb_fluoro", -6.0, 4.0, 30.0)
	if hum:
		hallway.add_child(hum)
		hum.position = Vector3(0, HEIGHT - 0.4, -CELL)
		hum.play()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
