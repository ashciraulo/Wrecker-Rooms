extends Node
## Renders a fixed set of camera views of the Workshop to PNG, for art review.
## Needs a display (use xvfb-run in the cloud):
##   godot --rendering-driver opengl3 --audio-driver Dummy res://tools/capture_shots.tscn -- out=/tmp/shots
## Add area=back_lot for the Back Lot's views (positions there are in the Back Lot's space),
## or area=<id> for an area from AREA_SHOTS (e.g. wash_bay).
## shop=only skips the views and just renders both catalogue tabs mid-game.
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
const YARD_SHOTS := [
	["yard_arrive", Vector3(17.0, 0.1, 1.5), 90.0, -4.0],
	["yard_hub", Vector3(0.0, 0.1, 9.0), 0.0, 8.0],
	["yard_bays", Vector3(9.0, 0.1, -5.5), 30.0, -12.0],
	["yard_saloon", Vector3(4.5, 0.1, -6.4), 0.0, -28.0],
	["yard_ute", Vector3(-10.0, 0.1, 6.0), -60.0, -20.0],
	["yard_gap", Vector3(-6.0, 0.1, -12.0), 0.0, 4.0],
	["yard_lane", Vector3(-6.0, 0.1, -22.6), 90.0, 0.0],
	["yard_shelter", Vector3(12.0, 0.1, 8.5), -40.0, 0.0],
	["yard_office", Vector3(20.0, 0.1, 0.5), -100.0, -6.0],
	["yard_car_n", Vector3(8.2, 0.1, -9.2), 80.0, -14.0],
	["yard_car_s", Vector3(-9.8, 0.1, 9.2), -80.0, -14.0],
	["yard_car_s2", Vector3(0.8, 0.1, 9.6), 100.0, -14.0],
]
## Views in areas 3 onwards, keyed by area id; positions in that area's space.
const AREA_SHOTS := {
	"pipeworks": [
		["arrive", Vector3(7.0, 0.1, 21.3), 0.0, -2.0],
		["corridor", Vector3(-7.0, 0.1, 17.0), 0.0, -2.0],
		["car", Vector3(-14.0, 0.1, 9.3), 180.0, -14.0],
		["valve", Vector3(-2.0, 0.1, -7.0), 90.0, -8.0],
		["junction", Vector3(7.0, 0.1, 10.0), 0.0, 4.0],
		["long_way", Vector3(-7.0, 0.1, -26.0), 0.0, -2.0],
		["boiler", Vector3(-7.0, 0.1, -80.0), 0.0, -6.0],
		["log", Vector3(8.6, 0.1, 20.2), 180.0, 0.0],
	],
	"quarters": [
		["arrive", Vector3(0.0, 0.1, 22.5), 0.0, -2.0],
		["corridor", Vector3(0.0, 0.1, 12.0), 0.0, -2.0],
		["dorm", Vector3(-4.0, 0.1, -2.0), 120.0, -8.0],
		["showers", Vector3(-3.5, 0.1, -20.5), 120.0, -10.0],
		["canteen", Vector3(4.0, 0.1, 2.0), -60.0, -6.0],
		["loop", Vector3(0.0, 0.1, -50.0), 0.0, -2.0],
		["lockers", Vector3(-4.0, 0.1, 14.0), 110.0, -6.0],
		["end_room", Vector3(0.0, 0.1, -105.0), 0.0, -8.0],
	],
	"showroom": [
		["arrive", Vector3(-4.0, 0.1, 18.5), 0.0, -2.0],
		["entrance_back", Vector3(-4.0, 0.1, 14.0), 180.0, 2.0],
		["car", Vector3(-8.5, 0.1, 11.5), 50.0, -12.0],
		["office", Vector3(-17.0, 0.1, 2.5), 40.0, -8.0],
		["maze", Vector3(4.0, 0.1, 0.0), 90.0, -2.0],
		["corner", Vector3(18.0, 0.1, -14.0), -140.0, -4.0],
	],
	"wash_bay": [
		["arrive", Vector3(18.4, 0.1, 12.0), 90.0, -4.0],
		["overview", Vector3(0.0, 0.1, 13.0), 0.0, -6.0],
		["lane", Vector3(0.0, 0.1, 6.0), 0.0, -10.0],
		["car", Vector3(2.7, 0.1, -2.4), 40.0, -22.0],
		["pool", Vector3(-12.0, 0.1, -2.0), 80.0, -10.0],
		["gantry", Vector3(0.0, 0.1, -8.6), 0.0, 8.0],
		["hub", Vector3(0.0, 0.1, 11.0), 180.0, 2.0],
		["walkway", Vector3(-5.5, 0.1, 8.0), 10.0, -4.0],
	],
}
const WORKSHOP_DOOR_SHOTS := [
	["shelf_door", Vector3(-6.0, 0.05, -1.0), 60.0, -4.0],
]

var out_dir := "/tmp/shots"
var area := "workshop"
var shop_only := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out_dir = a.substr(4)
		elif a.begins_with("area="):
			area = a.substr(5)
		elif a == "shop=only":
			shop_only = true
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
	var shots := SHOTS
	if shop_only:
		# Mid-game catalogue: Back Lot open, coffee bought, a few things affordable.
		shots = []
		GameState.quota_index = 7
		GameState.owned[&"back_lot_key"] = 1
		GameState.owned[&"coffee"] = 1
		GameState.owned[&"gofer"] = 1
		GameState.owned[&"dual_spanners"] = 1
		GameState.cash = 1500
	if area == "back_lot":
		GameState.owned[&"back_lot_key"] = 1
		ws.back_lot.open_shelf(false)
		shots = WORKSHOP_DOOR_SHOTS + YARD_SHOTS
	var wa: WreckArea = ws.get_area(StringName(area))
	if wa:
		GameState.owned[StringName(wa.key_id)] = 1
		GameState.owned[&"back_lot_key"] = 1
		shots = [["yard_gate", Vector3(-18.0, 0.1, 12.5), 180.0, 0.0]]
		for a in AREA_SHOTS.get(area, []):
			shots.append(["%s_%s" % [area, a[0]], a[1], a[2], a[3]])
	for s in shots:
		var p: Player = ws.player
		if wa and String(s[0]).begins_with(area):
			p.global_position = wa.to_global(s[1])
		else:
			p.global_position = ws.back_lot.to_global(s[1]) if String(s[0]).begins_with("yard") else s[1]
		ws.sync_areas()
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
	ws.hud.show_shop_tab(&"skills")
	for i in 6:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/shot_zz_shop_skills.png" % out_dir)
	get_tree().quit()
