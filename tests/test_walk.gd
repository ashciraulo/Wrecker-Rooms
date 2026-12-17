class_name TestWalk
extends RefCounted
## Test helper: walks the player through the hallways between the Workshop and the areas.


## Walks the player from inside the Workshop through a Passage into its area (or back), a
## few centimetres per physics frame along the hallway's waypoints, opening the doors.
static func through(tree: SceneTree, ws: Workshop, p: Passage, inward: bool) -> void:
	GameState.owned[p.key_id] = 1
	if p.area_id == &"back_lot":
		ws.back_lot.open_shelf(false)
	var pts: Array[Vector3] = []
	var near := p.near_points()
	var far := p.far_points()
	if inward:
		pts.append(p.near_xf * Vector3(0, 0, 1.6))
		pts.append_array(near)
		far.reverse()
		pts.append_array(far)
		pts.append(p.far_xf * Vector3(0, 0, 1.6))
	else:
		pts.append(p.far_xf * Vector3(0, 0, 1.6))
		pts.append_array(far)
		near.reverse()
		pts.append_array(near)
		pts.append(p.near_xf * Vector3(0, 0, 1.6))
	p.near_door.open(p.near_xf * Vector3(0, 0, 2), false)
	p.far_door.open(p.far_xf * Vector3(0, 0, 2), false)
	var player := ws.player
	player.global_position = pts[0] + Vector3(0, 0.05, 0)
	await tree.physics_frame
	var i := 1
	var guard := 0
	var dir := Vector3.ZERO
	while i < pts.size() and guard < 4000:
		guard += 1
		var at := player.global_position
		var goal := pts[i] + Vector3(0, 0.05, 0)
		if at.distance_to(goal) > 30.0:
			# The next waypoint is in the other copy: keep walking until the seam moves us.
			player.global_position = at + dir * 0.15
		elif at.distance_to(goal) < 0.2:
			i += 1
			continue
		else:
			dir = (goal - at).normalized()
			player.global_position = at.move_toward(goal, 0.15)
		await tree.physics_frame
		if dir != Vector3.ZERO and at.distance_to(player.global_position) > 30.0:
			dir = (pts[i] + Vector3(0, 0.05, 0) - player.global_position).normalized()
	await tree.physics_frame
	await tree.physics_frame
