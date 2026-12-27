class_name Art
extends RefCounted
## The Workshop's art kit: textures, surface materials and low-poly mesh helpers.
## Everything goes through shaders/ps1_surface.gdshader so the whole game shares one look
## (nearest-filtered textures, fog). Textures come from tools/make_textures.py.

const SHADER_PATH := "res://shaders/ps1_surface.gdshader"

static var _shader: Shader
static var _textures: Dictionary = {}
static var _cache: Dictionary = {}

## Named surfaces. Keys: tex, color, scale (repeats per metre), mask (tint by alpha),
## rough, metal, spec, world (world-space triplanar), emit, emit_tex, uv (use mesh UVs), cut.
const SURFACES := {
	"concrete": {"tex": "concrete", "color": Color(1, 0.97, 0.9), "scale": 0.5, "world": true},
	"wall": {"tex": "block_wall", "color": Color(0.78, 0.72, 0.54), "scale": 1.25, "world": true},
	"wall_lower": {"tex": "wall_scuffs", "color": Color(0.27, 0.4, 0.33), "scale": 1.25, "mask": true, "world": true},
	"ceiling": {"tex": "ceiling", "color": Color(0.8, 0.78, 0.72), "scale": 0.5, "world": true},
	"roller_door": {"tex": "roller_door", "color": Color(0.62, 0.66, 0.66), "scale": 2.0, "metal": 0.3, "spec": 0.5},
	"steel": {"tex": "steel", "scale": 1.5, "metal": 0.5, "rough": 0.55, "spec": 0.5},
	"steel_dark": {"tex": "steel", "color": Color(0.45, 0.46, 0.46), "scale": 1.5, "metal": 0.4, "rough": 0.6},
	"diamond_plate": {"tex": "diamond_plate", "scale": 2.0, "metal": 0.5, "rough": 0.5, "spec": 0.5},
	"wood": {"tex": "wood", "scale": 1.5},
	"pegboard": {"tex": "pegboard", "scale": 1.6},
	"hazard": {"tex": "hazard", "scale": 2.5},
	"cardboard": {"tex": "cardboard", "scale": 2.4},
	"tyre": {"tex": "tyre", "scale": 3.0, "rough": 0.95, "spec": 0.1},
	"rubber": {"tex": "concrete", "color": Color(0.16, 0.16, 0.17), "scale": 3.0, "rough": 0.95, "spec": 0.1},
	"engine": {"tex": "engine", "scale": 2.0, "metal": 0.3, "rough": 0.7},
	"grille": {"tex": "grille", "scale": 2.5, "metal": 0.3},
	"seat": {"tex": "seat_fabric", "scale": 2.0, "rough": 1.0, "spec": 0.05},
	"chalkboard": {"tex": "chalkboard", "scale": 1.0},
	"plastic_dark": {"tex": "steel", "color": Color(0.14, 0.14, 0.15), "scale": 2.0, "rough": 0.6},
	"yellow_line": {"tex": "concrete", "color": Color(1.3, 1.0, 0.25), "scale": 0.5, "world": true},
	"window": {"tex": "window", "uv": true, "emit": Color(0.92, 0.95, 1.0), "emit_energy": 1.6, "emit_tex": true},
	"tube": {"tex": "", "color": Color(1, 0.96, 0.82), "emit": Color(1, 0.95, 0.78), "emit_energy": 4.0},
	"headlight": {"tex": "", "color": Color(0.9, 0.88, 0.75), "emit": Color(0.9, 0.85, 0.6), "emit_energy": 0.25, "spec": 0.8, "rough": 0.2},
	"taillight": {"tex": "", "color": Color(0.6, 0.06, 0.04), "emit": Color(0.6, 0.05, 0.03), "emit_energy": 0.3, "spec": 0.8, "rough": 0.2},
	"oil_stain": {"tex": "oil_stain", "uv": true, "cut": 0.3},
	"wheel_face": {"tex": "wheel_face", "uv": true, "cut": 0.5, "metal": 0.3},
	"plate": {"tex": "plate", "uv": true},
	"poster_employee": {"tex": "poster_employee", "uv": true},
	"poster_safety": {"tex": "poster_safety", "uv": true},
	"calendar": {"tex": "calendar", "uv": true},
	"chute_sign": {"tex": "chute_sign", "uv": true, "emit": Color(1, 0.85, 0.5), "emit_energy": 0.15, "emit_tex": true},
}


static func shader() -> Shader:
	if _shader == null:
		_shader = load(SHADER_PATH)
	return _shader


static func tex(tex_name: String) -> Texture2D:
	if tex_name == "":
		return null
	if not _textures.has(tex_name):
		_textures[tex_name] = load("res://assets/textures/%s.png" % tex_name)
	return _textures[tex_name]


## A named surface from SURFACES, optionally re-tinted.
static func surface(surface_name: String, tint: Variant = null) -> ShaderMaterial:
	var key := surface_name + ("|" + (tint as Color).to_html() if tint is Color else "")
	if _cache.has(key):
		return _cache[key]
	var d: Dictionary = SURFACES.get(surface_name, SURFACES["steel"])
	var m := make(d.get("tex", "steel"), tint if tint is Color else d.get("color", Color.WHITE), d)
	_cache[key] = m
	return m


## A painted surface (car body, painted steel) tinted to a colour, with rust or chips unpainted.
static func paint(color: Color, tex_name := "car_paint", scale := 2.0) -> ShaderMaterial:
	var key := "paint|%s|%s|%s" % [tex_name, color.to_html(), scale]
	if not _cache.has(key):
		_cache[key] = make(tex_name, color, {"scale": scale, "mask": true, "rough": 0.55, "spec": 0.45})
	return _cache[key]


static func make(tex_name: String, color: Color, d: Dictionary = {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader()
	m.set_shader_parameter("albedo", color)
	var t := tex(tex_name)
	if t:
		m.set_shader_parameter("albedo_tex", t)
	var s: float = d.get("scale", 1.0)
	m.set_shader_parameter("uv_scale", Vector2(s, s) if not d.get("uv", false) else Vector2.ONE)
	m.set_shader_parameter("triplanar", not d.get("uv", false))
	m.set_shader_parameter("world_space", d.get("world", false))
	m.set_shader_parameter("tint_mask", d.get("mask", false))
	m.set_shader_parameter("roughness", d.get("rough", 0.85))
	m.set_shader_parameter("metallic", d.get("metal", 0.0))
	m.set_shader_parameter("specular", d.get("spec", 0.3))
	m.set_shader_parameter("alpha_cut", d.get("cut", 0.0))
	# Lamps, screens and printed signs stay legible. Everything else ages with the takeover.
	m.set_shader_parameter("wear", d.get("wear", 0.0 if d.has("emit") or d.has("cut") else 0.5 if d.get("uv", false) else 1.0))
	m.set_shader_parameter("grime_tex", preload("res://assets/textures/grime.png"))
	if d.has("emit"):
		m.set_shader_parameter("emission", d.emit)
		m.set_shader_parameter("emission_energy", d.get("emit_energy", 1.0))
		m.set_shader_parameter("emission_textured", d.get("emit_tex", false))
	return m


# --- Mesh helpers ------------------------------------------------------------------------

static func box(parent: Node3D, center: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = material
	mi.position = center
	parent.add_child(mi)
	return mi


## A static box with collision on the world layer.
# One collider and separate upper and lower meshes. No hidden wall face behind tiles.
static func banded(parent: Node3D, center: Vector3, size: Vector3, wall: Material, tile: Material, height: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = Greybox.LAYER_WORLD
	body.collision_mask = 0
	body.position = center
	parent.add_child(body)
	Greybox.box_shape(body, Vector3.ZERO, size)
	box(body, Vector3.UP * height * .5, Vector3(size.x, size.y-height, size.z), wall)
	box(body, Vector3.DOWN * (size.y-height) * .5, Vector3(size.x, height, size.z), tile)
	return body


static func solid(parent: Node3D, center: Vector3, size: Vector3, material: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = Greybox.LAYER_WORLD
	body.collision_mask = 0
	body.position = center
	parent.add_child(body)
	box(body, Vector3.ZERO, size, material)
	Greybox.box_shape(body, Vector3.ZERO, size)
	return body


## A flat quad facing +Z in its own space, using the texture's UVs (signs, posters, decals).
static func quad(parent: Node3D, center: Vector3, size: Vector2, material: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = size
	mi.mesh = qm
	mi.material_override = material
	mi.position = center
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## A decal lying flat on the floor.
static func floor_decal(parent: Node3D, center: Vector3, size: Vector2, material: Material, yaw := 0.0) -> MeshInstance3D:
	return quad(parent, center, size, material, Vector3(-PI / 2, yaw, 0))


static func cylinder(parent: Node3D, center: Vector3, radius: float, height: float, material: Material, segments := 10, rot := Vector3.ZERO, top_radius := -1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius if top_radius < 0.0 else top_radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = segments
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = material
	mi.position = center
	mi.rotation = rot
	parent.add_child(mi)
	return mi


## A wedge: a box whose top face slopes from `h_front` (at -X... +X side) to `h_back`.
## size.x along X, size.z along Z; the bottom sits at center.y.
static func wedge(parent: Node3D, base_center: Vector3, size_x: float, size_z: float, h_neg_x: float, h_pos_x: float, material: Material) -> MeshInstance3D:
	var hx := size_x * 0.5
	var hz := size_z * 0.5
	var v := [
		Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), Vector3(hx, 0, hz), Vector3(-hx, 0, hz),
		Vector3(-hx, h_neg_x, -hz), Vector3(hx, h_pos_x, -hz), Vector3(hx, h_pos_x, hz), Vector3(-hx, h_neg_x, hz),
	]
	var faces := [[0, 1, 2, 3], [7, 6, 5, 4], [4, 5, 1, 0], [6, 7, 3, 2], [5, 6, 2, 1], [7, 4, 0, 3]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f in faces:
		var a: Vector3 = v[f[0]]
		var b: Vector3 = v[f[1]]
		var c: Vector3 = v[f[2]]
		var d: Vector3 = v[f[3]]
		if a.distance_to(b) < 0.0001 and c.distance_to(d) < 0.0001:
			continue
		var n := (c - a).cross(b - a).normalized()
		for tri in [[a, b, c], [a, c, d]]:
			for p in tri:
				st.set_normal(n)
				st.set_uv(Vector2(p.x + p.z, p.y))
				st.add_vertex(p)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = material
	mi.position = base_center
	parent.add_child(mi)
	return mi


## Floor-standing label with the house font settings.
static func sign_text(parent: Node3D, text: String, pos: Vector3, pixel_size: float, color: Color, font_size := 32) -> Label3D:
	return Greybox.label(parent, text, pos, pixel_size, color, font_size)


## A flat polygon (in the XY plane, any winding, may be concave) extruded along Z from z0 to z1.
## Used for car panels with wheel cutouts and sloped pillars.
static func extrude(parent: Node3D, poly: PackedVector2Array, z0: float, z1: float, material: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if Geometry2D.is_polygon_clockwise(poly):
		poly.reverse()
	var tris := Geometry2D.triangulate_polygon(poly)
	# Godot treats clockwise triangles as front faces. The +Z cap is wound clockwise seen from
	# +Z and the -Z cap clockwise seen from -Z, so both face outwards and survive back-face culling.
	for i in range(0, tris.size(), 3):
		for k in [2, 1, 0]:
			var p := poly[tris[i + k]]
			st.set_normal(Vector3.BACK)
			st.set_uv(p)
			st.add_vertex(Vector3(p.x, p.y, z1))
		for k in [0, 1, 2]:
			var p := poly[tris[i + k]]
			st.set_normal(Vector3.FORWARD)
			st.set_uv(p)
			st.add_vertex(Vector3(p.x, p.y, z0))
	# Walls.
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var e := b - a
		if e.length() < 0.0001:
			continue
		var n := Vector3(e.y, -e.x, 0).normalized()
		var quad := [Vector3(a.x, a.y, z0), Vector3(b.x, b.y, z0), Vector3(b.x, b.y, z1), Vector3(a.x, a.y, z1)]
		for idx in [0, 2, 1, 0, 3, 2]:
			st.set_normal(n)
			st.set_uv(Vector2(quad[idx].z, quad[idx].y))
			st.add_vertex(quad[idx])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = material
	parent.add_child(mi)
	return mi
