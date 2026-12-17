class_name ScareSpot
extends RefCounted
## Finds a spot for a sighting near the player, at the edge of their view, instead of a
## hand-placed spot at the far end of a big room (Ash's playtest, 2026-12-17: in the big
## areas the Auditor was lurking where nobody had any reason to look). The spot is in the
## given area, on its floor, with room to stand, and in plain sight from the player's eyes.


## A floor point (world) `min_d`..`max_d` metres from the player, off to the side of where
## they're looking (view dot between dot_min and dot_max), or null. `ok` (optional) gets the
## candidate point and can refuse it.
static func near_view(player: Node3D, zone: StringName, min_d: float, max_d: float, dot_min: float, dot_max: float,
		rng: RandomNumberGenerator, ok: Callable = Callable()) -> Variant:
	if player == null or not player.is_inside_tree():
		return null
	var cam: Node3D = player.camera if "camera" in player and player.camera else player
	var eye := cam.global_position
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		return null
	fwd = fwd.normalized()
	var space := player.get_world_3d().direct_space_state
	var lo := acos(clampf(dot_max, -1.0, 1.0))
	var hi := acos(clampf(dot_min, -1.0, 1.0))
	for i in 48:
		var ang := rng.randf_range(lo, hi) * (1.0 if rng.randf() < 0.5 else -1.0)
		var dir := fwd.rotated(Vector3.UP, ang)
		var p := player.global_position + dir * rng.randf_range(min_d, max_d)
		p.y = 0.0
		if Workshop.area_id_at(p) != zone:
			continue
		if not _floor(space, p) or not _fits(space, p):
			continue
		var d := fwd.dot((p + Vector3.UP * 1.4 - eye).normalized())
		if d < dot_min or d > dot_max:
			continue
		if not _clear(space, eye, p + Vector3.UP * 1.4) or not _clear(space, eye, p + Vector3.UP * 0.4):
			continue
		if ok.is_valid() and not ok.call(p):
			continue
		return p
	return null


static func _floor(space: PhysicsDirectSpaceState3D, p: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.4, p + Vector3.DOWN * 0.4, Greybox.LAYER_WORLD)
	return not space.intersect_ray(q).is_empty()


static func _fits(space: PhysicsDirectSpaceState3D, p: Vector3) -> bool:
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.6, 1.9, 0.6)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis(), p + Vector3.UP * 1.1)
	q.collision_mask = Greybox.LAYER_WORLD
	return space.intersect_shape(q, 1).is_empty()


static func _clear(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, Greybox.LAYER_WORLD))
	return hit.is_empty() or (hit.position as Vector3).distance_to(to) < 0.2
