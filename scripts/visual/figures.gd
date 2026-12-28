extends RefCounted
## Builds the tall employee who becomes the Gullet. art_src/gullet.py models them once for each
## stage of the takeover, so they have always changed exactly as much as the workshop has.

const Takeover := preload("res://scripts/world/takeover.gd")


static func overtime(host: Node3D, stage := 0) -> Skeleton3D:
	stage = clampi(stage, 0, Takeover.STAGES)
	var change := stage / float(Takeover.STAGES)
	var model: Node = (load("res://assets/takeover/gullet/%d.glb" % stage) as PackedScene).instantiate()
	host.add_child(model)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var kind := String(mesh.name)
		var mat := Takeover.flesh_material(kind)
		if kind == "hide":
			mat.shader = preload("res://scripts/visual/gullet.gdshader")
			mat.set_shader_parameter("weave", 3.4)
			mat.set_shader_parameter("lift", 1.1 + .32 * change)
			mat.set_shader_parameter("change", change)
			mat.set_shader_parameter("glow", OvertimeFigure.GLOW)
		else:
			mat.set_shader_parameter("skinned", true)
			mat.set_shader_parameter("moves", 0.)
			mat.set_shader_parameter("facing", Vector3.FORWARD)
			mat.set_shader_parameter("human", 1. - smoothstep(.12, .5, change))
		mesh.material_override = mat
	return model.find_children("*", "Skeleton3D", true, false)[0]
