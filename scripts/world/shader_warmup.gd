class_name ShaderWarmup
extends RefCounted
## The Compatibility renderer compiles a material's shader the first time it's drawn (and
## again for each new mix of fog, glow and lights). Done mid-game, that's the freeze you get
## the first time you walk into an area. So while the game loads, behind a black screen, a
## spare camera looks around inside every area (each with its own sky, fog and lights) and
## down every hallway (with a half-way blend), so all of that is compiled up front.

const FRAMES_PER_VIEW := 1
## Shaders stay compiled for the rest of the run, so later loads (a failed shift, a new
## game) skip it.
static var done := false
const EYE := 1.6


## Runs the warm-up. Await it. The player's own camera is current again afterwards.
static func run(ws: Workshop, show_screen := true) -> void:
	done = true
	var tree := ws.get_tree()
	var screen: CanvasLayer = null
	if show_screen:
		screen = _screen(ws)
	var player_input: bool = ws.player.input_enabled if ws.player else true
	if ws.player:
		ws.player.input_enabled = false
	var cam := Camera3D.new()
	cam.name = "WarmupCamera"
	cam.fov = 75.0
	cam.near = 0.03
	cam.far = Player.VIEW_DISTANCE
	ws.add_child(cam)
	cam.current = true
	# The Workshop, from the middle.
	ws.looks.force(&"workshop")
	await _look_around(tree, cam, Vector3(0, EYE, 0))
	for id in ws.passages:
		var p: Passage = ws.passages[id]
		if not is_instance_valid(p):
			continue
		# Down the hallway, both copies, part-blended: before the middle (the Workshop's
		# kind of fog), and near the end (the area's fog, its lights coming up).
		for k in [0.3, 0.8]:
			ws.looks.force(&"workshop", id, k)
			for xf in [p.seam_frame(true), p.seam_frame(false)]:
				for yaw in [0.0, PI]:  # both ways along the hallway
					cam.global_transform = Transform3D(xf.basis * Basis(Vector3.UP, yaw), xf.origin + Vector3(0, EYE, 0))
					await _frames(tree, FRAMES_PER_VIEW)
		# Inside the area: just in from its door, and from its middle.
		ws.looks.force(id)
		await _look_around(tree, cam, p.far_xf * Vector3(0, EYE, 2.5))
		var middle: Variant = _area_middle(ws, id)
		if middle != null:
			await _look_around(tree, cam, middle + Vector3(0, EYE, 0))
	cam.current = false
	cam.queue_free()
	if ws.player:
		ws.player.camera.current = true
		ws.player.input_enabled = player_input
	ws.looks.release()
	if screen:
		var rect := screen.get_child(0) as ColorRect
		var tw := screen.create_tween()
		tw.tween_property(rect, "modulate:a", 0.0, 0.4)
		tw.tween_callback(screen.queue_free)


static func _area_middle(ws: Workshop, id: StringName) -> Variant:
	if id == &"back_lot":
		return BackLot.ORIGIN
	var a := ws.get_area(id)
	return a.origin + a.arrive_pos if a else null


static func _look_around(tree: SceneTree, cam: Camera3D, pos: Vector3) -> void:
	for i in 4:
		cam.global_transform = Transform3D(Basis(Vector3.UP, i * PI / 2), pos)
		await _frames(tree, FRAMES_PER_VIEW)
	# And down at the floor, where most of the clutter is.
	cam.global_transform = Transform3D(Basis(Vector3.UP, 0.0) * Basis(Vector3.RIGHT, -1.0), pos)
	await _frames(tree, FRAMES_PER_VIEW)


static func _frames(tree: SceneTree, n: int) -> void:
	for i in n:
		await tree.process_frame


static func _screen(ws: Workshop) -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.name = "WarmupScreen"
	layer.layer = 100
	var rect := ColorRect.new()
	rect.color = Color(0.02, 0.018, 0.015)
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(rect)
	var label := Label.new()
	label.text = "CLOCKING IN..."
	label.add_theme_color_override(&"font_color", Color(0.85, 0.8, 0.6))
	label.add_theme_font_size_override(&"font_size", 22)
	label.set_anchors_preset(Control.PRESET_CENTER)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.grow_vertical = Control.GROW_DIRECTION_BOTH
	rect.add_child(label)
	ws.add_child(layer)
	return layer
