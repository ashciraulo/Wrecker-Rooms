extends Node3D
## Renders every car body in data/cars/ from fixed angles, whole and part-stripped, so shell
## changes can be reviewed side by side. Needs a display (xvfb-run in the cloud):
##   godot --rendering-driver opengl3 --audio-driver Dummy res://tools/capture_cars.tscn -- out=/tmp/cars
## Writes car_<id>_<state>_<view>.png.

const VIEWS := {
	"front34": Vector3(4.2, 1.6, 3.4),
	"rear34": Vector3(-4.2, 1.6, 3.4),
	"side": Vector3(0.0, 1.0, 5.2),
	"close": Vector3(2.4, 1.1, 2.6),
}
## Where each view looks; close-up frames the front quarter and front door.
const LOOK := {"close": Vector3(1.0, 0.6, 0.8)}
## States: whole, and with the outer parts off (what a half-stripped car looks like).
const STRIP := ["front_bumper", "rear_bumper", "front_door_l", "front_door_r", "rear_door_l", "rear_door_r",
	"wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr", "bull_bar", "tailgate"]

var out_dir := "/tmp/cars"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out_dir = a.substr(4)
	DirAccess.make_dir_recursive_absolute(out_dir)
	Prop.muted = true
	_run.call_deferred()


func _run() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.25, 0.27, 0.3)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.7, 0.7)
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50), deg_to_rad(30), 0)
	add_child(sun)
	Art.solid(self, Vector3(0, -0.1, 0), Vector3(20, 0.2, 20), Art.surface("concrete"))
	var cam := Camera3D.new()
	cam.fov = 50
	add_child(cam)
	cam.current = true
	var dir := DirAccess.open("res://data/cars")
	for f in dir.get_files():
		if not f.ends_with(".tres"):
			continue
		var def: CarDef = load("res://data/cars/" + f)
		for state in ["whole", "stripped"]:
			var car := Car.new()
			add_child(car)
			car.build(def, STRIP if state == "stripped" else [], def.body_color)
			for v in VIEWS:
				cam.position = VIEWS[v]
				cam.look_at(LOOK.get(v, Vector3(0, 0.7, 0)))
				for i in 4:
					await get_tree().process_frame
				get_viewport().get_texture().get_image().save_png("%s/car_%s_%s_%s.png" % [out_dir, def.id, state, v])
			car.free()
			for p in get_tree().get_nodes_in_group(&"loose_parts"):
				p.queue_free()
			await get_tree().process_frame
	print("done")
	get_tree().quit()
