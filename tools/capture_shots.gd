extends Node
## Renders a fixed set of camera views of the Workshop to PNG, for art review.
## Needs a display (use xvfb-run in the cloud):
##   godot --rendering-driver opengl3 --audio-driver Dummy res://tools/capture_shots.tscn -- out=/tmp/shots
## Writes shot_<name>.png at the window size.

const SHOTS := [
	# name, player position, yaw (deg), pitch (deg)
	["overview", Vector3(0, 0.05, 6.5), 0.0, -8.0],
	["bay", Vector3(1.6, 0.05, -0.2), 35.0, -18.0],
	["chute", Vector3(-6.5, 0.05, 4.6), 180.0, -5.0],
	["back_wall", Vector3(4.0, 0.05, 2.0), 140.0, 2.0],
	["left_wall", Vector3(-4.5, 0.05, 1.0), 70.0, -4.0],
	["wheel", Vector3(0.9, 0.05, -1.0), 15.0, -38.0],
	["board", Vector3(-1.5, 0.05, 5.6), 180.0, 12.0],
	["terminal", Vector3(6.5, 0.05, 6.3), 180.0, -28.0],
	["car_front", Vector3(0.9, 0.05, -6.7), 165.0, -28.0],
	["chute_display", Vector3(-6.5, 0.05, 6.2), 180.0, 8.0],
	["exhaust", Vector3(0.45, 0.05, 0.4), 0.0, -40.0],
]

var out_dir := "/tmp/shots"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out_dir = a.substr(4)
		elif a == "wobble=off":
			Art.set_wobble(false)
	DirAccess.make_dir_recursive_absolute(out_dir)
	Prop.muted = true
	_run.call_deferred()


func _run() -> void:
	var ws = load("res://scenes/main.tscn").instantiate()
	ws.use_save = false
	get_tree().root.add_child(ws)
	get_tree().current_scene = ws
	for i in 30:
		await get_tree().process_frame
	ws.hud.visible = false
	for s in SHOTS:
		var p: Player = ws.player
		p.global_position = s[1]
		p.rotation.y = deg_to_rad(s[2])
		p.camera.rotation.x = deg_to_rad(s[3])
		p.velocity = Vector3.ZERO
		for i in 12:
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/shot_%s.png" % [out_dir, s[0]])
		print("saved ", s[0])
	# The catalogue, with the HUD on.
	ws.hud.visible = true
	ws.hud.open_shop()
	for i in 6:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/shot_zz_shop.png" % out_dir)
	get_tree().quit()
