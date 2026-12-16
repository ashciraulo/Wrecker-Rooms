class_name Chute
extends Node3D
## The collection point. Parts that land in the hopper become cash. Built facing local +Z.

signal part_consumed(part: Part, value: int)

const STEEL := Color(0.42, 0.45, 0.43)
const STEEL_DARK := Color(0.22, 0.23, 0.23)

var intake: Area3D
var display: Label3D
var mouth: Node3D


func _ready() -> void:
	var w := 1.9
	var parts := [
		[Vector3(0, 1.6, 0.05), Vector3(w, 3.2, 0.1), STEEL_DARK],      # back plate
		[Vector3(-w / 2, 0.55, 0.65), Vector3(0.1, 1.1, 1.2), STEEL],  # left side
		[Vector3(w / 2, 0.55, 0.65), Vector3(0.1, 1.1, 1.2), STEEL],   # right side
		[Vector3(0, 0.45, 1.25), Vector3(w + 0.1, 0.9, 0.1), STEEL],   # front lip
		[Vector3(0, 0.1, 0.65), Vector3(w, 0.2, 1.2), STEEL_DARK],     # floor
		[Vector3(0, 2.75, 0.45), Vector3(w + 0.2, 0.15, 0.9), STEEL],  # hood
	]
	for p in parts:
		var body := Greybox.solid(self, p[0], p[1], p[2])
		body.set_meta(&"interact_target", self)
	# Dark throat so it reads as a hole.
	Greybox.box_mesh(self, Vector3(0, 0.21, 0.65), Vector3(w - 0.12, 0.02, 1.1), Color(0.02, 0.02, 0.02))
	# Hazard stripe on the lip.
	Greybox.box_mesh(self, Vector3(0, 0.88, 1.31), Vector3(w + 0.1, 0.06, 0.02), Color(0.85, 0.65, 0.1), 0.2)
	var sign_label := Greybox.label(self, "THE CHUTE", Vector3(0, 2.4, 0.11), 0.012, Color(0.9, 0.85, 0.7), 48)
	sign_label.name = "Sign"
	display = Greybox.label(self, "$0", Vector3(0, 1.75, 0.11), 0.01, Color(0.4, 1.0, 0.5), 48)
	display.name = "Scale"
	Greybox.box_mesh(self, Vector3(0, 1.75, 0.105), Vector3(0.9, 0.35, 0.01), Color(0.02, 0.05, 0.03))

	intake = Area3D.new()
	intake.collision_layer = 0
	intake.collision_mask = Greybox.LAYER_LOOSE
	intake.position = Vector3(0, 0.6, 0.65)
	add_child(intake)
	Greybox.box_shape(intake, Vector3.ZERO, Vector3(w - 0.2, 0.8, 1.0))
	intake.body_entered.connect(_on_body_entered)

	mouth = Node3D.new()
	mouth.position = Vector3(0, 1.0, 0.65)
	add_child(mouth)


func _on_body_entered(body: Node) -> void:
	if body is Part and not body.attached and not body.held:
		consume(body)


func consume(part: Part) -> void:
	if part.consumed:
		return
	part.consumed = true
	part.remove_from_group(&"loose_parts")
	var value := part.def.value
	GameState.add_cash(value)
	if part.def.category != &"":
		GameState.bump_stat(StringName("delivered." + part.def.category))
	GameState.bump_stat(&"delivered")
	display.text = "+$%d" % value
	Sfx.play_3d(&"chute_swallow", mouth.global_position, -6.0, 1.0)
	Sfx.play_3d(&"cash", mouth.global_position, -6.0, 1.0, 0.03)
	Greybox.float_text(get_parent(), "+$%d" % value, mouth.global_position + global_basis * Vector3(0, 0.3, 0.8))
	Prop.event("first_deposit")
	if part.def.category == &"engines":
		Prop.event("first_engine")
	part_consumed.emit(part, value)
	# Swallow it: sink into the hopper and vanish.
	part.freeze = true
	part.collision_layer = 0
	part.collision_mask = 0
	var tw := part.create_tween()
	tw.set_parallel(true)
	tw.tween_property(part, "global_position", global_position + global_basis * Vector3(0, -0.4, 0.65), 0.45).set_ease(Tween.EASE_IN)
	tw.tween_property(part, "scale", Vector3.ONE * 0.2, 0.45).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(part.queue_free)


func get_prompt(player) -> String:
	if player.held.is_empty():
		return "The Chute. Bring parts here."
	var total := 0
	for p in player.held:
		total += p.def.value
	return "[E] Feed the Chute  +$%d" % total


func interact(player) -> void:
	player.deposit_all(self)
