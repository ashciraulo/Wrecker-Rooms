class_name Greybox
extends RefCounted
## Helpers for building grey-box geometry in code, with a shared low-res grime texture.

const LAYER_WORLD := 1
const LAYER_LOOSE := 2
const LAYER_PLAYER := 4
const LAYER_BOLTS := 8

static var _materials: Dictionary = {}
static var _grime: Texture2D


static func grime() -> Texture2D:
	if _grime == null:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.frequency = 0.09
		noise.fractal_octaves = 3
		var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
		for y in 64:
			for x in 64:
				# Seamless-ish tiling by sampling a torus.
				var a := TAU * x / 64.0
				var b := TAU * y / 64.0
				var n := noise.get_noise_3d(cos(a) * 10.0, sin(a) * 10.0 + cos(b) * 10.0, sin(b) * 10.0)
				var v := clampf(0.9 + n * 0.16, 0.0, 1.0)
				img.set_pixel(x, y, Color(v, v, v))
		_grime = ImageTexture.create_from_image(img)
	return _grime


## A plain tinted surface with the shared grime texture, on the house shader (so it gets the
## same vertex snap and filtering as the textured art). Prefer Art.surface() for new art.
static func mat(color: Color, emission: float = 0.0, textured: bool = true) -> Material:
	var key := "%s|%s|%s" % [color.to_html(), emission, textured]
	if _materials.has(key):
		return _materials[key]
	var d := {"scale": 1.5, "rough": 0.9, "spec": 0.2}
	if emission > 0.0:
		d["emit"] = color
		d["emit_energy"] = emission
	var m := Art.make("", color, d)
	if textured:
		m.set_shader_parameter("albedo_tex", grime())
	_materials[key] = m
	return m


static func box_mesh(parent: Node3D, center: Vector3, size: Vector3, color: Color, emission: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat(color, emission)
	mi.position = center
	parent.add_child(mi)
	return mi


static func box_shape(body: CollisionObject3D, center: Vector3, size: Vector3) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = center
	body.add_child(cs)
	return cs


## A static, solid box: mesh plus collision on the world layer.
static func solid(parent: Node3D, center: Vector3, size: Vector3, color: Color, emission: float = 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD
	body.collision_mask = 0
	body.position = center
	parent.add_child(body)
	box_mesh(body, Vector3.ZERO, size, color, emission)
	box_shape(body, Vector3.ZERO, size)
	return body


static func label(parent: Node3D, text: String, pos: Vector3, pixel_size: float = 0.01, color: Color = Color.WHITE, font_size: int = 32, max_width: float = 0.0) -> Label3D:
	var l: Label3D
	if max_width > 0.0:
		var fl := FitLabel3D.new()
		fl.max_width = max_width
		fl.base_pixel_size = pixel_size
		l = fl
	else:
		l = Label3D.new()
	l.text = text
	l.position = pos
	l.pixel_size = pixel_size
	l.font_size = font_size
	l.modulate = color
	l.outline_size = 0
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	l.double_sided = false
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(l)
	return l


## Floating "+$8" style text that rises and fades.
static func float_text(world: Node, text: String, pos: Vector3, color: Color = Color(1.0, 0.85, 0.3)) -> void:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.pixel_size = 0.004
	l.font_size = 48
	l.outline_size = 8
	l.modulate = color
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	world.add_child(l)
	l.global_position = pos
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "global_position", pos + Vector3(0, 0.8, 0), 1.2).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 1.2).set_delay(0.4)
	tw.chain().tween_callback(l.queue_free)
