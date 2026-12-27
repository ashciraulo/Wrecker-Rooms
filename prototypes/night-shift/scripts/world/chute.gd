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
	# Art: a bolted steel hopper, dark green hood, worn hazard lip, and a pipe up into the roof.
	var back := Art.surface("steel_dark")
	var side := Art.paint(Color(0.3, 0.36, 0.3), "painted_metal", 2.0)
	var floor_mat := Art.surface("diamond_plate")
	var parts := [
		[Vector3(0, 1.6, 0.05), Vector3(w, 3.2, 0.1), back],      # back plate
		[Vector3(-w / 2, 0.55, 0.65), Vector3(0.1, 1.1, 1.2), side],  # left side
		[Vector3(w / 2, 0.55, 0.65), Vector3(0.1, 1.1, 1.2), side],   # right side
		[Vector3(0, 0.45, 1.25), Vector3(w + 0.1, 0.9, 0.1), side],   # front lip
		[Vector3(0, 0.1, 0.65), Vector3(w, 0.2, 1.2), floor_mat],     # floor
		[Vector3(0, 2.75, 0.45), Vector3(w + 0.2, 0.15, 0.9), side],  # hood
	]
	for p in parts:
		var body := Art.solid(self, p[0], p[1], p[2])
		body.set_meta(&"interact_target", self)
	# Dark throat so it reads as a hole, and sloped inner walls feeding it.
	Art.box(self, Vector3(0, 0.21, 0.65), Vector3(w - 0.12, 0.02, 1.1), Greybox.mat(Color(0.02, 0.02, 0.02), 0.0, false))
	Art.box(self, Vector3(0, 0.6, 0.12), Vector3(w - 0.12, 0.8, 0.04), Greybox.mat(Color(0.05, 0.05, 0.045)))
	# Hazard stripe on the lip, and on the hood's front edge.
	Art.box(self, Vector3(0, 0.84, 1.31), Vector3(w + 0.1, 0.12, 0.02), Art.surface("hazard"))
	Art.box(self, Vector3(0, 2.75, 0.905), Vector3(w + 0.2, 0.15, 0.02), Art.surface("hazard"))
	# Hood skirt sloping down to the back plate.
	Art.wedge(self, Vector3(0, 2.45, 0.45), 0.9, w, 0.3, 0.0, side).rotation.y = PI / 2
	# Rivet rows on the back plate.
	var rivet := Art.surface("steel")
	for i in 9:
		for y in [0.25, 2.55, 3.1]:
			Art.box(self, Vector3(-w / 2 + 0.12 + i * (w - 0.24) / 8.0, y, 0.105), Vector3(0.03, 0.03, 0.015), rivet)
	# Exhaust pipe from the hood up into the roof, where the parts go.
	Art.cylinder(self, Vector3(0, 4.05, 0.45), 0.28, 2.4, Art.surface("steel_dark"), 10)
	Art.cylinder(self, Vector3(0, 3.0, 0.45), 0.32, 0.12, side, 10)
	# Sign and the scale readout.
	Art.quad(self, Vector3(0, 2.38, 0.11), Vector2(1.4, 0.35), Art.surface("chute_sign"))
	display = Greybox.label(self, "$0", Vector3(0, 1.75, 0.145), 0.01, Color(0.4, 1.0, 0.5), 48, 0.84)
	display.name = "Scale"
	Art.box(self, Vector3(0, 1.75, 0.11), Vector3(1.0, 0.45, 0.03), Art.paint(Color(0.55, 0.52, 0.45), "painted_metal", 4.0))
	Art.box(self, Vector3(0, 1.75, 0.125), Vector3(0.9, 0.35, 0.01), Greybox.mat(Color(0.02, 0.06, 0.03), 0.3, false))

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

# Both handheld and bot transfers resolve at this same scale. Never create a second sale.
func transmit(part: Part) -> void:
	if not is_instance_valid(part) or part.consumed or not part.held:
		return
	var src := part.global_position
	Sfx.play_3d(&"car_rise",src,-11,2.4)
	Greybox.float_text(part.get_tree().current_scene if part.get_tree().current_scene else get_parent(), "SENT   +$%d" % part.def.value, src + Vector3.UP*.25,Color("9fffea"))
	part.reparent(get_parent(),true)
	part.held = false
	part.global_position = mouth.global_position + Vector3.UP*.4
	GameState.bump_stat(&"transfers")
	consume(part)
