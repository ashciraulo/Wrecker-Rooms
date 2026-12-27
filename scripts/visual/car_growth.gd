class_name CarGrowth
extends RefCounted
## The takeover's tissue on a vehicle. art_src/car_growth.py fuses it to each body and cuts it by
## owning part, so a part leaves with the flesh that grew on it. Cars start clean, and get
## thicker growth at stages 2, 4 and 6.

const SAME_BODY := {&"line_saloon": "saloon", &"line_ute": "ute"}


static func level_for(stage: int) -> int:
	return clampi(stage / 2, 0, 3)


## Puts one owner's share of the growth on a node: the car's shell or one part.
static func dress(host: Node3D, owner_id: String, car_id: StringName, offset: Vector3, stage: int, live := false) -> void:
	var level := level_for(stage)
	if int(host.get_meta(&"growth", 0)) == level:
		return
	host.set_meta(&"growth", level)
	for old in host.find_children("Growth*", "MeshInstance3D", false, false):
		old.name = "Old"
		old.queue_free()
	var path := "res://assets/takeover/cars/%s.glb" % SAME_BODY.get(car_id, String(car_id))
	if level == 0 or not ResourceLoader.exists(path):
		return
	var source: Node = (load(path) as PackedScene).instantiate()
	for mesh: MeshInstance3D in source.get_children():
		var fields := String(mesh.name).split("--")
		if int(fields[0]) != level or fields[1] != owner_id:
			continue
		var skin := MeshInstance3D.new()
		skin.name = "Growth" + fields[2]
		skin.mesh = mesh.mesh
		skin.position = -offset
		skin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		skin.material_override = _material(fields[2])
		host.add_child(skin)
		if live:
			var mat: ShaderMaterial = skin.material_override.duplicate()
			skin.material_override = mat
			mat.set_shader_parameter("emergence", 0.)
			skin.create_tween().tween_property(mat, "shader_parameter/emergence", 1., 6.)
	source.free()


static var _materials := {}


static func _material(kind: String) -> ShaderMaterial:
	if not _materials.has(kind):
		var mat: ShaderMaterial = preload("res://scripts/world/takeover.gd").flesh_material(kind)
		if kind == "eye":
			mat.set_shader_parameter("ball", .115)
			mat.set_shader_parameter("facing", Vector3.RIGHT)
		_materials[kind] = mat
	return _materials[kind]
