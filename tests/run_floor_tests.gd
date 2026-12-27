extends Node
var ws: Workshop
var checks := 0
var failures := 0
var samples := 0

func _ready() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL ",label)
		failures += 1


# Probe from below so parked cars and furniture cannot hide a missing slab.
func supported(pos: Vector3) -> bool:
	samples += 1
	var query := PhysicsRayQueryParameters3D.create(pos-Vector3.UP*.85,pos+Vector3.UP*.08,Greybox.LAYER_WORLD)
	query.hit_from_inside = true
	return not ws.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func scan(room: Node3D, box: Rect2, spacing := 1.0) -> void:
	var missed := 0
	for i in ceili(box.size.x/spacing):
		for j in ceili(box.size.y/spacing):
			var pt := box.position + Vector2((i+.5)*spacing,(j+.5)*spacing)
			if box.has_point(pt) and not supported(room.to_global(Vector3(pt.x,0,pt.y))):
				if missed < 2:
					print(room.name, " gap at ",pt)
				missed += 1
	check(missed == 0,"%s %s missing %d samples" % [room.name,box,missed])


func run() -> void:
	GameState.autosave_enabled = false
	GameState.reset()
	Prop.muted = true
	ws = Workshop.new()
	ws.use_save = false
	add_child(ws)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var pw := ws.get_area(&"pipeworks") as Pipeworks
	var q := ws.get_area(&"quarters") as Quarters
	var uc := ws.get_area(&"undercroft")
	scan(ws,Rect2(-10,-8,20,16))
	scan(ws.back_lot,Rect2(-24,-18,48,36))
	scan(ws.back_lot,Rect2(-60,-24,108,3))
	scan(ws.get_area(&"showroom"),Rect2(-24,-20,48,40))
	scan(ws.get_area(&"wash_bay"),Rect2(-20,-17.5,40,35))
	scan(uc,Rect2(-30,-17,60,34))
	for i in 96:
		check(supported(uc.to_global(Vector3(30.5+i,-(i+.5)*.125,0))),"ramp %d" % i)
	scan(ws.get_area(&"assembly"),Rect2(-70,-70,140,140),2)
	scan(q,Rect2(-23.5,-36,47,60))
	scan(q,Rect2(-1.5,-108,3,72),.5)
	scan(q,Rect2(-4,-114,8,6),.25)
	for lane in Pipeworks.LINES:
		scan(pw,Rect2(lane-1.75,-22.75,3.5,45.5),.5)
		scan(pw,Rect2(-22.75,lane-1.75,45.5,3.5),.5)
	scan(pw,Rect2(-8.75,-82.8,3.5,60),.25)
	scan(pw,Rect2(-11,-90.8,8,8),.2)
	for hall in ws.passages.values():
		for points in [hall.near_points(),hall.far_points()]:
			for i in points.size()-1:
				for j in 16:
					check(supported(points[i].lerp(points[i+1],j/16.0)), "passage %s at %s" % [hall.area_id,points[i].lerp(points[i+1],j/16.0)])
	print("Floor samples ",samples)
	var player := ws.player
	player.global_position = pw.to_global(Vector3(-7,.04,-84))
	ws.sync_areas()
	pw._physics_process(.016)
	var visits := pw.long_visits
	for x in [-3.45,-4.95,-7.0]:
		var pos := pw.to_global(Vector3(x,.04,-86.8))
		player.global_position = pos
		player.velocity = Vector3.FORWARD
		pw._physics_process(.016)
		check(player.global_position == pos and pw.long_visits == visits,"no wrap on return from note")
	player.velocity = Vector3.ZERO
	await get_tree().create_timer(.4).timeout
	var ground := player.global_position
	player.global_position.y = -6
	await get_tree().create_timer(.2).timeout
	check(player.global_position.distance_to(ground)<.2,"recover beside note")
	GameState.start_shift()
	var guard = ws.get_node("FloorGuard")
	for dest in [q.to_global(Vector3(0,.04,-55)),ws.back_lot.to_global(Vector3(30,.04,BackLot.LANE_Z))]:
		player.global_position = dest
		ws.sync_areas()
		await get_tree().create_timer(.8).timeout
		check(guard.remaining > 0 and player.global_position.y < -1,"scripted fall %s" % dest)
		await get_tree().create_timer(2.2).timeout
		check(player.input_enabled and player.is_on_floor() and player.global_position.distance_to(dest)<.2,"restored %s" % dest)
	ws.queue_free()
	await get_tree().create_timer(2, true, false, true).timeout
	print(checks," checks, ",failures," failed")
	get_tree().quit(int(failures>0))
