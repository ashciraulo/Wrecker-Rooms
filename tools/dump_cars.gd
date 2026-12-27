extends Node
## Writes every car's visible triangles, grouped by the part that owns them, for art_src/car_growth.py:
##   godot --headless res://tools/dump_cars.tscn -- out=/tmp/cars.json

func _ready() -> void:
	var out := "/tmp/cars.json"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
	Prop.muted = true
	var cars := {}
	for file in DirAccess.get_files_at("res://data/cars"):
		if not file.trim_suffix(".remap").ends_with(".tres"):
			continue
		var def: CarDef = load("res://data/cars/" + file.trim_suffix(".remap"))
		var car := Car.new()
		add_child(car)
		car.build(def)
		var groups := {"shell": _triangles(car.shell, car)}
		var bolts := []
		for id in car.parts:
			var part: Part = car.parts[id]
			groups[String(id)] = _triangles(part, car)
			for bolt in part.bolts:
				var at: Vector3 = car.to_local(bolt.global_position)
				bolts.append([at.x, at.y, at.z])
		cars[String(def.id)] = {"groups": groups, "bolts": bolts, "body": _dims(def)}
		car.free()
	FileAccess.open(out, FileAccess.WRITE).store_string(JSON.stringify(cars))
	get_tree().quit()


func _dims(def: CarDef) -> Dictionary:
	var d := CarBody.dims(def)
	return {"style": d.style, "nose": d.nose, "tail": d.tail, "side": d.side_z, "sill": d.sill_y, "belt": d.belt, "roof": d.roof,
		"cf": d.cf, "cr": d.cr, "rf": d.roof_front, "rb": d.roof_back, "wb": d.wb, "wr": d.wr}


func _triangles(host: Node3D, car: Car) -> Array:
	var list := []
	for mesh: MeshInstance3D in host.find_children("*", "MeshInstance3D", true, false):
		if mesh.get_parent() is Bolt:
			continue
		var to_car := car.global_transform.affine_inverse() * mesh.global_transform
		for v in mesh.mesh.get_faces():
			var q := to_car * v
			list.append_array([snappedf(q.x, .001), snappedf(q.y, .001), snappedf(q.z, .001)])
	return list
