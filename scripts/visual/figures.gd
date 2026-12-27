extends RefCounted
## Builds the Gullet. art_src/gullet.py models it at three ages on one rig, and it comes out
## looking as old as the takeover is.

const Takeover := preload("res://scripts/world/takeover.gd")


static func age_for(stage: int) -> int:
	return 0 if stage < 3 else 1 if stage < 6 else 2


static func overtime(host: Node3D, stage := 0) -> Skeleton3D:
	var model := preload("res://assets/takeover/gullet.glb").instantiate()
	host.add_child(model)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var fields := String(mesh.name).split("_")
		if int(fields[0]) != age_for(stage):
			mesh.free()
			continue
		var mat := Takeover.flesh_material(fields[1])
		if fields[1] == "hide":
			mat.shader = preload("res://scripts/visual/gullet.gdshader")
			mat.set_shader_parameter("weave", 3.4)
			mat.set_shader_parameter("lift", 1. + .16 * age_for(stage) + .1)
		else:
			mat.set_shader_parameter("skinned", true)
			mat.set_shader_parameter("moves", 0.)
			mat.set_shader_parameter("facing", Vector3.FORWARD)
		mesh.material_override = mat
	return model.find_children("*", "Skeleton3D", true, false)[0]
