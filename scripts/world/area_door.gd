class_name AreaDoor
extends Node3D
## A steel door that takes the player to another place in the world (another area, or back),
## with a fade (Workshop.travel). Locked until `key_id` is owned. Built facing local +Z: the
## player stands on the +Z side to use it.

var workshop: Workshop
## Where the door leads, in world space, and which way the player faces on arrival.
var target_pos := Vector3.ZERO
var target_yaw := 0.0
## Upgrade needed to open it (empty: always open).
var key_id: StringName = &""
var label_text := "DOOR"
var prompt_text := "[E] Go through"
var locked_text := "Locked."
var leaf_color := Color(0.55, 0.58, 0.55)
## Prop event played the first time the player arrives through this door.
var arrive_event := ""


func _ready() -> void:
	var frame := Art.paint(Color(0.3, 0.32, 0.3), "painted_metal", 3.0)
	var leaf := Art.paint(leaf_color, "painted_metal", 3.0)
	var body := Art.solid(self, Vector3(0, 1.05, 0.03), Vector3(1.0, 2.1, 0.06), leaf)
	body.set_meta(&"interact_target", self)
	for sx in [-0.56, 0.56]:
		Art.solid(self, Vector3(sx, 1.1, 0.03), Vector3(0.1, 2.2, 0.1), frame)
	Art.box(self, Vector3(0, 2.18, 0.03), Vector3(1.22, 0.1, 0.1), frame)
	Art.box(self, Vector3(0, 1.0, 0.08), Vector3(0.8, 0.05, 0.05), Art.surface("steel"))  # push bar
	Art.box(self, Vector3(0, 1.6, 0.065), Vector3(0.3, 0.3, 0.01), Greybox.mat(Color(0.85, 0.86, 0.85), 0.6, false))
	Greybox.label(self, label_text, Vector3(0, 2.0, 0.065), 0.0045, Color(0.1, 0.1, 0.1), 32)


func is_open() -> bool:
	return key_id == &"" or GameState.owns(key_id)


func get_prompt(_player) -> String:
	return prompt_text if is_open() else locked_text


func interact(_player) -> void:
	if not is_open():
		Sfx.play_3d(&"door_rattle", global_position + Vector3.UP, -8.0, 1.1)
		return
	var ev := arrive_event
	workshop.travel(target_pos, target_yaw, func(): if ev != "": Prop.event(ev))
