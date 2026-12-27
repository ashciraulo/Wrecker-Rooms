extends RefCounted

const COLORS := {"hide":"c0816e", "void":"0d0307", "amber":"ff9021",
	"pupil":"110309","enamel":"ffdda1","slime":"ffbaa2"}
static var grain: NoiseTexture2D

static func overtime(host: Node3D) -> Skeleton3D:
	var model := preload("res://assets/takeover/gullet.glb").instantiate()
	host.add_child(model)
	if not grain:
		grain = NoiseTexture2D.new()
		var noise := FastNoiseLite.new()
		noise.frequency = .012
		noise.fractal_octaves = 5
		grain.noise = noise
		grain.seamless = true
	for mesh in model.find_children("*","MeshInstance3D",true,false):
		var kind := String(mesh.mesh.surface_get_material(0).resource_name).trim_prefix("gullet_")
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://scripts/visual/gullet.gdshader")
		mat.set_shader_parameter("field",grain)
		mat.set_shader_parameter("base",Color(COLORS[kind]))
		mat.set_shader_parameter("tissue",kind == "hide")
		mat.set_shader_parameter("teeth",kind == "enamel")
		mat.set_shader_parameter("glow",4. if kind == "amber" else .31)
		mesh.material_override = mat
	return model.find_children("*","Skeleton3D",true,false)[0]
