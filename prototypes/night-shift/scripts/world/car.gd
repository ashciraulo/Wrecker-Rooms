class_name Car
extends Node3D
## A car on a bay: a fixed shell plus bolted-on parts built from a CarDef.

signal crushed(car: Car)
signal stripped(car: Car)

var def: CarDef
var parts: Dictionary = {}  # id -> Part (only those still attached)
var removed: Array[StringName] = []
var shell: StaticBody3D
var is_crushed := false
## How many parts have popped off so far; spreads their landing spots apart.
var pop_count := 0
var body_color: Color


func build(car_def: CarDef, already_removed: Array = [], color: Variant = null) -> void:
	def = car_def
	body_color = color if color is Color else def.body_color
	shell = StaticBody3D.new()
	shell.collision_layer = Greybox.LAYER_WORLD
	shell.collision_mask = 0
	shell.set_meta(&"interact_target", self)
	add_child(shell)
	for i in range(0, def.shell_boxes.size(), 2):
		var c := def.shell_boxes[i]
		var s := def.shell_boxes[i + 1]
		if not PartLook.drawn_by_body(def, c, s):
			Art.box(shell, c, s, PartLook.shell_material(i / 2, c, s, body_color))
		Greybox.box_shape(shell, c, s)
	PartLook.dress_shell(shell, def, body_color)
	for pd in def.parts:
		if StringName(pd.id) in already_removed.map(func(x): return StringName(x)):
			removed.append(pd.id)
			continue
		var p := Part.create(pd, body_color, def.id)
		add_child(p)
		p.attach_to(self)
		parts[pd.id] = p


func has_part(id: StringName) -> bool:
	return parts.has(id)


## Stripped means every part is off, except an engine the player can't lift yet may stay in.
func is_stripped() -> bool:
	for id in parts:
		if parts[id].def.needs_upgrade == &"":
			return false
	return true


func on_part_detached(p: Part) -> void:
	parts.erase(p.def.id)
	removed.append(p.def.id)
	if is_stripped():
		stripped.emit(self)


func get_prompt(_player) -> String:
	if is_crushed:
		return ""
	if is_stripped():
		var extra := ""
		if parts.size() > 0:
			extra = "  (the engine goes with it)"
		return "[Hold E] Send the shell to the crusher  +$%d%s" % [def.shell_value, extra]
	return "%s: %d parts left" % [def.display_name, parts.size()]


## Scrapping can't be undone, so it needs a one-second hold rather than a tap.
const SCRAP_HOLD_TIME := 1.0


func get_hold_time() -> float:
	return SCRAP_HOLD_TIME if is_stripped() and not is_crushed else 0.0


func interact(_player) -> void:
	if is_crushed or not is_stripped():
		return
	crush()


func crush() -> void:
	is_crushed = true
	Sfx.play_3d(&"crush", global_position + Vector3.UP, 0.0)
	GameState.add_cash(def.shell_value)
	GameState.bump_stat(&"crushed")
	Greybox.float_text(get_parent(), "+$%d" % def.shell_value, global_position + Vector3.UP * 1.6)
	Prop.event("first_crush")
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3(1.05, 0.25, 1.05), 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "position:y", position.y - 1.5, 0.9).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		crushed.emit(self)
		queue_free())


func save_state() -> Dictionary:
	var turns := {}
	for id in parts:
		var bolts: Array[Bolt] = parts[id].bolts
		if bolts.any(func(b): return b.progress > 0.0):
			turns[String(id)] = bolts.map(func(b): return b.progress)
	return {"turns": turns, "car": String(def.id), "removed": removed.map(func(x): return String(x)), "color": body_color.to_html(false)}


func restore_turns(turns: Dictionary) -> void:
	for id in turns:
		if not parts.has(id):
			continue
		var bolts: Array[Bolt] = parts[id].bolts
		for i in mini(bolts.size(), turns[id].size()):
			bolts[i].restore_progress(float(turns[id][i]))
