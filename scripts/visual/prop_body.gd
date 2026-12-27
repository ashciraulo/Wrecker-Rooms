class_name PropBody
extends Node3D
## One organism in several apertures. All instances share a single mesh.
## UV.x is distance along a root. Vertex colour separates enamel from skin.
static var flesh: ArrayMesh
static var tissue: ShaderMaterial
static var iris: ShaderMaterial
static var branches: ArrayMesh
var crown: MeshInstance3D
var eye: MeshInstance3D
var blink: Tween


static func grow(host: Node3D, at: Vector3, radius: float, yaw := 0.0) -> PropBody:
	var organ := PropBody.new()
	organ.name = "Prop"
	organ.position = at
	organ.rotation.y = yaw
	organ.scale = Vector3.ONE * radius
	host.add_child(organ)
	return organ


func _ready() -> void:
	if not flesh:
		_build()
	crown = MeshInstance3D.new()
	crown.mesh = flesh
	crown.material_override = tissue
	add_child(crown)
	eye = MeshInstance3D.new()
	var globe := SphereMesh.new()
	globe.radius = .39
	globe.height = .78
	eye.mesh = globe
	eye.material_override = iris
	eye.position.z = .21
	add_child(eye)
	add_to_group(&"prop_organs")


# Only the exposed body behind the intake has the secondary stalks.
func unfurl() -> void:
	if not branches:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in 9:
			_tube(st,_stalk(i),.135,false,true)
		branches = st.commit()
	var bundle := MeshInstance3D.new()
	bundle.mesh = branches
	bundle.material_override = tissue
	add_child(bundle)
	for i in 9:
		var bud := MeshInstance3D.new()
		bud.mesh = eye.mesh
		bud.material_override = iris
		bud.position = _stalk(i)[-1]
		bud.scale = Vector3.ONE * (.14 + .12*absf(sin(i*21.0)))
		bud.rotation.z = i*.41
		add_child(bud)


static func _stalk(i: int) -> PackedVector3Array:
	var path := PackedVector3Array()
	var a := TAU*i/9+.12*sin(i*7.0)
	for k in 16:
		var t := k/15.0
		var r := .27+t*(.43+.46*absf(sin(i*5.2)))
		var bend := a + .26*sin(4*t+i)
		path.append(Vector3(r*cos(bend),r*sin(bend),.14+.31*t))
	return path


func feed() -> void:
	if blink and blink.is_running():
		return
	eye.scale.y = .045
	blink = eye.create_tween()
	blink.tween_property(eye,"scale:y",1.0,.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)


static func _build() -> void:
	tissue = ShaderMaterial.new()
	tissue.shader = preload("res://scripts/visual/prop_skin.gdshader")
	iris = ShaderMaterial.new()
	iris.shader = preload("res://scripts/visual/prop_eye.gdshader")
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 716
	for j in 34:
		var angle := TAU*j/34
		var length := rng.randf_range(.52,1.7) if j%3 == 0 else rng.randf_range(.44,.89)
		var turn := rng.randf_range(-1.25,1.25)
		var path := PackedVector3Array()
		for i in 16:
			var t := i/15.0
			var a := angle + t*turn + sin(8*t+j)*.13*t
			var r := .28 + length*t
			path.append(Vector3(cos(a)*r,sin(a)*r,.2+.17*sin(t*7+j)*t+.19*sin(t*PI)-.18*t))
		_tube(st,path,.137,false)
	for j in 33:
		var a := TAU*j/33
		var v := Vector3(cos(a),sin(a),0)
		var path := PackedVector3Array()
		for i in 6:
			var t := i/5.0
			path.append(v*(.521-.24*t*t) + Vector3.BACK*(.31+t*(.22+.055*sin(j*13))))
		_tube(st,path,.054,true)
	flesh = st.commit()


# Lay out the coils in car space so different crown sizes never pull them off the rails.
func wrap_cabin(d: CarBody.Dims, rng: RandomNumberGenerator) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var roof := d.roof
	var edge := d.side_z
	var span := d.roof - d.belt
	var window := d.doors[0]
	var left := maxf(window.x, d.roof_back) + .14
	var right := minf(window.y, d.roof_front) - .11
	for side in [-1.0, 1.0]:
		for i in 4:
			var u: float = [0.0, .24, .69, 1.0][i] if side < 0 else [0.0, .41, .63, 1.0][i]
			var lane := lerpf(left, right, u)
			var offset := (u - .5) * .42
			var bend := rng.randf_range(-.1, .1)
			var depth := span * (.34 + .38 * absf(sin(i * 1.2 + side * .65)))
			var reach := rng.randf_range(.29, .61)
			var radius: float = [.036, .077, .048, .026][i]
			var sweep := .13 * cos(i * 2.4 + side)
			var path := PackedVector3Array([
				Vector3(position.x + offset * .5, roof + .13, .11),
				Vector3(position.x + offset + bend, roof + .1 + absf(bend), .36),
				Vector3(lane - .11 + bend + sweep, roof + .03 + radius, edge - .27),
				Vector3(lane + sweep, roof + .05 + radius * .8, edge - .035),
				Vector3(lane + sweep, roof + .03, edge + radius + .018),
				Vector3(lane + sweep * .48, roof - depth * .64, edge + radius + absf(bend)),
				Vector3(lane - sweep * .32, roof - depth, edge - .035),
				Vector3(lane - sweep, roof - depth + bend, edge - reach * .75),
				Vector3(lane + bend, d.belt - .05 + sweep, edge - reach),
				Vector3(lane + .15, d.belt - .12 + sweep, edge - reach + .09),
				Vector3(lane + .17, d.belt + sweep, edge - reach + .14)
			])
			var curve := PackedVector3Array()
			for j in path.size() - 1:
				for step in 5:
					var point := path[j].cubic_interpolate(path[j+1], path[maxi(0,j-1)],
						path[mini(j+2,path.size()-1)], step / 5.0)
					point.z *= side
					curve.append(point)
			_tube(st, curve, radius, false, true, true)
	var coils := MeshInstance3D.new()
	coils.name = "CabinCoils"
	coils.mesh = st.commit()
	coils.material_override = tissue
	add_child(coils)
	coils.transform = transform.affine_inverse()


static func _tube(st: SurfaceTool, path: PackedVector3Array, width: float, enamel: bool, anchored := false, coil := false) -> void:
	var prev := PackedVector3Array()
	var old_n := PackedVector3Array()
	var tangent := Vector3.RIGHT
	for i in path.size():
		var t := float(i)/(path.size()-1)
		var axis := (path[mini(i+1,path.size()-1)]-path[maxi(i-1,0)]).normalized()
		var side := axis.cross(Vector3.BACK).normalized()
		# Transport the ring through bends, including runs parallel to the Z axis.
		if coil:
			side = tangent.slide(axis).normalized()
			if side.is_zero_approx():
				side = axis.cross(Vector3.UP).normalized()
			tangent = side
		var up := axis.cross(side)
		var ring := PackedVector3Array()
		var normals := PackedVector3Array()
		for j in 7:
			var n := side*cos(TAU*j/7)+up*sin(TAU*j/7)
			ring.append(path[i]+n*width*pow(1.001-t*(.65 if anchored and not coil else 1.0),.79))
			normals.append(n)
		if i:
			for j in 7:
				var k := (j+1)%7
				for index in [j,k,j+7,k,k+7,j+7]:
					var u: int = index%7
					st.set_color(Color(float(enamel),float(anchored),float(coil)))
					st.set_uv(Vector2(t if index >= 7 else float(i-1)/(path.size()-1),0))
					st.set_normal(normals[u] if index >= 7 else old_n[u])
					st.add_vertex(ring[u] if index >= 7 else prev[u])
		prev = ring
		old_n = normals
