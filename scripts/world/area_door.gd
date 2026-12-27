class_name AreaDoor
extends Node3D
## A hinged steel door that really opens: [E] swings it away from whoever opened it, and the
## doorway behind it is walked through (no fade). Locked until `key_id` is owned (and
## `lock_check`, if set, returns true). Built in the doorway plane, centred on x = 0, with the
## label on the local +Z face; the doorway is DOORWAY_W wide and DOORWAY_H tall.
##
## A Passage builds one at each end of its hallway; anything can also stand one on its own.

signal opened
signal closed

const DOORWAY_W := 1.4
const DOORWAY_H := 2.4
const LEAF_W := 1.3
const LEAF_H := 2.3
const SWING := deg_to_rad(100.0)
const SWING_TIME := 0.55

## Upgrade needed to open it (empty: never locked).
var key_id: StringName = &""
## Optional extra condition: returns true while the door must stay locked (the Back Lot shelf).
var lock_check: Callable = Callable()
var label_text := "DOOR"
## What the other face says (empty: the same as label_text).
var back_label_text := ""
var prompt_text := "[E] Open"
var close_text := "[E] Close"
var locked_text := "Locked."
var leaf_color := Color(0.55, 0.58, 0.55)
## Whether the leaf is open (or opening).
var is_open := false

var hinge: Node3D
var leaf: StaticBody3D
var _tween: Tween


func _ready() -> void:
	add_to_group(&"area_doors")
	var frame := Art.paint(Color(0.3, 0.32, 0.3), "painted_metal", 3.0)
	var leaf_mat := Art.paint(leaf_color, "painted_metal", 3.0)
	# Frame: two jambs and a head, inside the doorway so they never block it.
	for sx in [-1.0, 1.0]:
		Art.box(self, Vector3(sx * (DOORWAY_W / 2 - 0.03), (DOORWAY_H - 0.06) / 2, 0), Vector3(0.06, DOORWAY_H - 0.06, 0.16), frame)
	Art.box(self, Vector3(0, DOORWAY_H - 0.03, 0), Vector3(DOORWAY_W, 0.06, 0.16), frame)
	# The leaf hangs on a hinge at the left jamb (looking at the label side).
	hinge = Node3D.new()
	hinge.name = "Hinge"
	hinge.position = Vector3(-LEAF_W / 2, 0, 0)
	add_child(hinge)
	leaf = StaticBody3D.new()
	leaf.name = "Leaf"
	leaf.collision_layer = Greybox.LAYER_WORLD
	leaf.collision_mask = 0
	leaf.position = Vector3(LEAF_W / 2, 0, 0)
	leaf.set_meta(&"interact_target", self)
	hinge.add_child(leaf)
	Greybox.box_shape(leaf, Vector3(0, LEAF_H / 2 + 0.03, 0), Vector3(LEAF_W, LEAF_H, 0.06))
	Art.box(leaf, Vector3(0, LEAF_H / 2 + 0.03, 0), Vector3(LEAF_W, LEAF_H, 0.06), leaf_mat)
	for side in [-1.0, 1.0]:
		Art.box(leaf, Vector3(0.05, 1.0, side * 0.05), Vector3(0.9, 0.05, 0.05), Art.surface("steel"))  # push bars
		Art.box(leaf, Vector3(0, 1.62, side * 0.035), Vector3(0.3, 0.3, 0.01), Greybox.mat(Color(0.85, 0.86, 0.85), 0.6, false))
	Greybox.label(leaf, label_text, Vector3(0, 2.0, 0.035), 0.0045, Color(0.1, 0.1, 0.1), 32)
	Greybox.label(leaf, back_label_text if back_label_text != "" else label_text, Vector3(0, 2.0, -0.035), 0.0045, Color(0.1, 0.1, 0.1), 32).rotation.y = PI


func is_locked() -> bool:
	if key_id != &"" and not GameState.owns(key_id):
		return true
	return lock_check.is_valid() and bool(lock_check.call())


func get_prompt(_player) -> String:
	if is_open:
		return close_text
	return locked_text if is_locked() else prompt_text


func interact(player) -> void:
	if is_open:
		close()
		return
	if is_locked():
		Sfx.play_3d(&"door_rattle", global_position + Vector3.UP, -8.0, 1.1)
		return
	open(player.global_position if player is Node3D else global_position + global_basis.z)


## Swings the leaf away from `from` (a world position on one side of the door).
func open(from: Vector3, animate := true) -> void:
	if is_open:
		return
	is_open = true
	var side := signf(to_local(from).z)
	if side == 0.0:
		side = 1.0
	# Rotating +angle about Y sends the leaf's free edge towards local -Z.
	_swing(SWING * side, animate)
	if animate:
		Sfx.play_3d(&"door_rattle", global_position + Vector3.UP, -6.0, 0.8)
	opened.emit()


func close(animate := true) -> void:
	if not is_open:
		return
	is_open = false
	_swing(0.0, animate)
	if animate:
		Sfx.play_3d(&"clunk", global_position + Vector3.UP, -10.0, 0.9)
	closed.emit()


func _swing(angle: float, animate: bool) -> void:
	if _tween:
		_tween.kill()
	if not animate or not is_inside_tree():
		if hinge:
			hinge.rotation.y = angle
		return
	_tween = create_tween()
	_tween.tween_property(hinge, "rotation:y", angle, SWING_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
