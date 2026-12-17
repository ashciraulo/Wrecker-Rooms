class_name AreaLooks
extends Node
## Sky, fog, ambient light, post-process grade and key lights, per area, and the smooth
## change between them. Each area registers its look (its own Environment, grade and any
## lights that only shine while you're there). In an area, or the Workshop, its own
## Environment is the one in use, so horror effects that tween it show straight away. Down
## a hallway (Passage) the Workshop's look blends into the area's as you walk, from the
## Workshop's door (all Workshop) to the area's door (all area), through one shared
## Environment that is rebuilt from both every frame. Nothing snaps at a doorway or at the
## seam: the blend reads the same number on both sides of it (Passage.progress).
##
## Rules for blending two Environments:
##   - colours and numbers lerp
##   - fog of two different modes (exponential vs depth) can't lerp: the first one thins
##     out to nothing by the middle of the hallway and the second one thickens from there
##   - glow fades its intensity, and is only switched off where it reaches zero
##   - a look's lights fade in over the last part of the walk (their colour, not their
##     energy, so the Overtime's tweens on energy still work)

const WORKSHOP := &"workshop"
## Where an area's lights start to come up (hallway progress 0..1).
const LIGHTS_FROM := 0.55

const LERP_FLOATS := [&"ambient_light_energy", &"tonemap_exposure", &"tonemap_white", &"ambient_light_sky_contribution"]
const LERP_COLORS := [&"background_color", &"ambient_light_color"]
const FOG_FLOATS := [&"fog_light_energy", &"fog_sun_scatter", &"fog_height", &"fog_height_density",
	&"fog_aerial_perspective", &"fog_sky_affect", &"fog_depth_begin", &"fog_depth_end", &"fog_depth_curve"]
const COPY_ENUMS := [&"background_mode", &"ambient_light_source", &"tonemap_mode", &"glow_blend_mode"]

var workshop: Node
## id -> {"env": Environment, "grade": Dictionary, "lights": Array[Light3D]}
var looks: Dictionary = {}
## The look in use: from -> to, t in 0..1 (t = 0: all `from`).
var from_id: StringName = WORKSHOP
var to_id: StringName = WORKSHOP
var t := 0.0
## The Environment the blend is drawn into while between two looks.
var blend_env := Environment.new()
var _base_grade: Dictionary = {}
var _light_colors: Dictionary = {}  # Light3D -> its own colour
var _forced := false
var _last_key := ""


func _init(p_workshop: Node = null) -> void:
	workshop = p_workshop
	name = "AreaLooks"


## Registers a look. `grade` keys missing here use the Workshop's (the post shader's values
## when the first look was added). `lights` are shown only in (or on the way to) this look.
func add_look(id: StringName, env: Environment, grade: Dictionary = {}, lights: Array = []) -> void:
	var post := _post()
	if _base_grade.is_empty() and post:
		for k in ["shadow_tone", "highlight_tone", "saturation", "contrast"]:
			var v: Variant = post.get_shader_parameter(k)
			if v == null and post.shader:
				# Never set on the material: the shader's own default is what's showing.
				v = RenderingServer.shader_get_parameter_default(post.shader.get_rid(), k)
			_base_grade[k] = v
	var ls: Array[Light3D] = []
	for l in lights:
		if l is Light3D:
			ls.append(l)
			_light_colors[l] = l.light_color
	looks[id] = {"env": env, "grade": grade, "lights": ls}
	_last_key = ""


func env_of(id: StringName) -> Environment:
	return looks[id].env if looks.has(id) else null


## The look the player is mostly in (the area once past the middle of a hallway).
func current_id() -> StringName:
	return to_id if t >= 0.5 else from_id


func _process(_delta: float) -> void:
	update()


## Works out the look from where the player is, and applies it if it changed.
func update() -> void:
	if _forced:
		return
	var p: Node3D = workshop.player if workshop else null
	if p == null or not is_instance_valid(p):
		return
	var pos := p.global_position
	var f := WORKSHOP
	var to := WORKSHOP
	var k := 0.0
	var in_passage := false
	for pa in workshop.passages.values():
		if is_instance_valid(pa) and pa.contains(pos):
			to = pa.area_id
			k = smoothstep(0.0, 1.0, pa.progress(pos))
			in_passage = true
			break
	if not in_passage:
		f = Workshop.area_id_at(pos)
		if not looks.has(f):
			f = WORKSHOP
		to = f
	_use(f, to, k)


## Holds one look (or a blend) regardless of the player, until release() (for warming up
## shaders while the game loads).
func force(f: StringName, to: StringName = &"", k := 0.0) -> void:
	_forced = true
	_use(f, to if to != &"" else f, k)


func release() -> void:
	_forced = false
	_last_key = ""
	update()


func _use(f: StringName, to: StringName, k: float) -> void:
	if not looks.has(f):
		f = WORKSHOP
	if not looks.has(to):
		to = WORKSHOP
	if f == to:
		k = 0.0
	elif k <= 0.0005:
		to = f
		k = 0.0
	elif k >= 0.9995:
		f = to
		k = 0.0
	from_id = f
	to_id = to
	t = k
	# A blended look is rebuilt every frame (horror effects may be tweening either side);
	# a plain one only when it changes.
	var key := "%s>%s" % [f, to]
	if k == 0.0 and key == _last_key:
		return
	_last_key = key
	_apply()


func _apply() -> void:
	var we := _world_env()
	var a: Dictionary = looks[from_id]
	var b: Dictionary = looks[to_id]
	if we:
		if t == 0.0:
			if we.environment != a.env:
				we.environment = a.env
		else:
			_blend(a.env, b.env, t)
			if we.environment != blend_env:
				we.environment = blend_env
	var post := _post()
	if post:
		for key in _base_grade:
			var va: Variant = a.grade.get(key, _base_grade[key])
			var vb: Variant = b.grade.get(key, _base_grade[key])
			if va == null or vb == null:
				continue
			post.set_shader_parameter(key, va if t == 0.0 else lerp(va, vb, t))
	# Lights: full in their own look, fading in over the end of the walk towards it.
	var lw := smoothstep(LIGHTS_FROM, 1.0, t)
	for id in looks:
		var w := 0.0
		if id == from_id:
			w = 1.0 if t == 0.0 else 0.0
		if id == to_id and t > 0.0:
			w = lw
		for l in looks[id].lights:
			if not is_instance_valid(l):
				continue
			var on := w > 0.0
			if l.visible != on:
				l.visible = on
			var c: Color = _light_colors.get(l, Color.WHITE)
			l.light_color = c if w >= 1.0 else c * w


func _blend(a: Environment, b: Environment, k: float) -> void:
	var e := blend_env
	var main := a if k < 0.5 else b
	for prop in COPY_ENUMS:
		e.set(prop, main.get(prop))
	for prop in LERP_FLOATS:
		e.set(prop, lerpf(a.get(prop), b.get(prop), k))
	for prop in LERP_COLORS:
		e.set(prop, (a.get(prop) as Color).lerp(b.get(prop), k))
	# Fog.
	var da := a.fog_density if a.fog_enabled else 0.0
	var db := b.fog_density if b.fog_enabled else 0.0
	var fa := a if a.fog_enabled else b
	var fb := b if b.fog_enabled else a
	e.fog_light_color = fa.fog_light_color.lerp(fb.fog_light_color, k)
	if fa.fog_mode == fb.fog_mode:
		e.fog_mode = fa.fog_mode
		e.fog_density = lerpf(da, db, k)
		for prop in FOG_FLOATS:
			e.set(prop, lerpf(fa.get(prop), fb.get(prop), k))
	else:
		# Different kinds of fog: thin the first out by the middle, then bring the second in.
		var src := fa if k < 0.5 else fb
		e.fog_mode = src.fog_mode
		e.fog_density = da * (1.0 - 2.0 * k) if k < 0.5 else db * (2.0 * k - 1.0)
		for prop in FOG_FLOATS:
			e.set(prop, src.get(prop))
	e.fog_enabled = a.fog_enabled or b.fog_enabled
	# Glow.
	var ga := a.glow_intensity if a.glow_enabled else 0.0
	var gb := b.glow_intensity if b.glow_enabled else 0.0
	var gsa := a if a.glow_enabled else b
	var gsb := b if b.glow_enabled else a
	e.glow_intensity = lerpf(ga, gb, k)
	e.glow_bloom = lerpf(gsa.glow_bloom, gsb.glow_bloom, k)
	e.glow_hdr_threshold = lerpf(gsa.glow_hdr_threshold, gsb.glow_hdr_threshold, k)
	e.glow_strength = lerpf(gsa.glow_strength, gsb.glow_strength, k)
	e.glow_enabled = e.glow_intensity > 0.001


func _world_env() -> WorldEnvironment:
	return workshop.world_environment() if workshop and workshop.has_method(&"world_environment") else null


func _post() -> ShaderMaterial:
	return workshop.post_material() if workshop and workshop.has_method(&"post_material") else null
