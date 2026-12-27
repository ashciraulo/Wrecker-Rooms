class_name RootKnot
extends Node3D
## One attachment per room. Old saves already hold their exploration progress.
var area: String
var organ: PropBody
var hit: StaticBody3D
var pulse: OmniLight3D


static func place(parent: Node3D, id: String, pos: Vector3, yaw := 0.0) -> void:
	var knot := RootKnot.new()
	knot.name = "Root_" + id
	knot.area = id
	knot.position = pos
	knot.rotation.y = yaw
	parent.add_child(knot)


static func cut(id: String) -> bool:
	return GameState.flags.get("root."+id, false) or GameState.flags.get("clue."+id, false)


func _ready() -> void:
	add_to_group(&"roots")
	hit = StaticBody3D.new()
	hit.collision_layer = Greybox.LAYER_BOLTS
	hit.collision_mask = 0
	hit.set_meta(&"interact_target",self)
	add_child(hit)
	Greybox.box_shape(hit,Vector3(0,0,.08),Vector3(.42,.42,.2))
	organ = PropBody.grow(self,Vector3(0,0,.04),.33)
	pulse = OmniLight3D.new()
	pulse.light_color = Color("ff772e")
	pulse.position.z = 0.38
	pulse.omni_range = 2.1
	add_child(pulse)
	if area == "workshop":
		GameState.quota_set_completed.connect(_first_clear)
	_sync.call_deferred()


func _process(_delta: float) -> void:
	pulse.light_energy = 0.55 + 0.4 * sin(GameState.play_time * 3.0)


func _first_clear(_index: int) -> void:
	if not cut(area) and not organ.visible:
		_sync()
		organ.feed()


func _sync() -> void:
	var awake := area != "workshop" or GameState.quota_index > 0
	organ.visible = awake and not cut(area)
	pulse.visible = organ.visible
	set_process(organ.visible)
	hit.collision_layer = Greybox.LAYER_BOLTS if organ.visible else 0


func get_prompt(_player) -> String:
	return "" if cut(area) else "[Hold E] Sever"


func get_hold_time() -> float:
	return 1.0


func interact(_player) -> void:
	if not organ.visible or cut(area):
		return
	GameState.flags["root."+area] = true
	hit.collision_layer = 0
	pulse.hide()
	set_process(false)
	Sfx.play_3d(&"chute_swallow",global_position,-3,.56)
	organ.create_tween().tween_property(organ,"scale",Vector3.ONE*.001,.36)
	var count := 0
	for root in get_tree().get_nodes_in_group(&"roots"):
		if cut(root.area):
			count += 1
	Greybox.float_text(self,"%d / 8" % count,global_position + Vector3.UP*.24)
	GameState.bump_stat(&"roots_cut")
