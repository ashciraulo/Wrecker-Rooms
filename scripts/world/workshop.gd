class_name Workshop
extends Node3D
## Area 1: the Workshop. Builds the grey-box room, the bays, the Chute and the props,
## and owns saving/restoring the world.

const CAR_PATHS := {&"hatchback": "res://data/cars/hatchback.tres"}
const BAYS := [Vector3(-6, 0, -3), Vector3(0, 0, -3), Vector3(6, 0, -3)]
const RESPAWN_DELAY := 4.0
const CAR_COLORS := [Color(0.55, 0.22, 0.16), Color(0.25, 0.33, 0.45), Color(0.62, 0.5, 0.2),
	Color(0.35, 0.4, 0.28), Color(0.62, 0.58, 0.5), Color(0.3, 0.3, 0.32)]

const CONCRETE := Color(0.42, 0.41, 0.38)
const WALL_UPPER := Color(0.66, 0.63, 0.52)
const WALL_LOWER := Color(0.3, 0.38, 0.34)
const WOOD := Color(0.45, 0.33, 0.22)
const STEEL := Color(0.36, 0.37, 0.38)

## Set false in tests to skip the save file and the intro.
var use_save := true
## Where this world loads its save from (tests point this elsewhere).
var save_path := "user://save.json"
var player: Player
var hud: Hud
var chute: Chute
var shop_terminal: WorkshopProps.ShopTerminal
var cars: Array = [null, null, null]
var gofers: Array[Gofer] = []
var _idle_cooldown := 0.0


func _ready() -> void:
	add_to_group(&"world")
	_build_environment()
	_build_room()
	_build_props()
	player = Player.new()
	player.name = "Player"
	add_child(player)
	player.position = Vector3(0, 0.05, 5)
	hud = Hud.new()
	add_child(hud)
	hud.bind_player(player)
	hud.new_game_requested.connect(new_game)
	shop_terminal.opened.connect(hud.open_shop)
	var post := CanvasLayer.new()
	post.layer = 1
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/retro_post.gdshader")
	rect.material = sm
	post.add_child(rect)
	add_child(post)
	var hum := AudioStreamPlayer.new()
	hum.stream = Sfx.sounds[&"hum"]
	hum.volume_db = -30.0
	hum.autoplay = true
	add_child(hum)

	GameState.item_bought.connect(func(_id): sync_gofers())
	var save := GameState.load_game(save_path) if use_save else {}
	if save.has("world"):
		_restore_world(save.world)
	else:
		if use_save:
			GameState.reset()
		var colors := CAR_COLORS.duplicate()
		colors.shuffle()
		for i in BAYS.size():
			spawn_car(i, [], colors[i], false)
		if use_save:
			get_tree().create_timer(1.2).timeout.connect(func(): Prop.event("intro"))
	sync_gofers()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	# Prop checks in if you stand around.
	_idle_cooldown -= delta
	if _idle_cooldown <= 0.0 and GameState.play_time - player.last_work_time > 90.0 and not Prop.is_speaking():
		_idle_cooldown = 150.0
		Prop.event_random("idle")


# --- Cars -------------------------------------------------------------------------

func car_def(id: StringName) -> CarDef:
	return load(CAR_PATHS.get(id, CAR_PATHS[&"hatchback"]))


func spawn_car(bay: int, removed: Array = [], color: Variant = null, rise: bool = true) -> Car:
	var car := Car.new()
	car.name = "Car%d" % bay
	add_child(car)
	car.position = BAYS[bay]
	car.rotation.y = PI / 2
	car.build(car_def(&"hatchback"), removed, color if color is Color else CAR_COLORS.pick_random())
	car.crushed.connect(_on_car_crushed.bind(bay))
	cars[bay] = car
	if rise:
		car.position.y = -1.6
		var tw := car.create_tween()
		tw.tween_property(car, "position:y", 0.0, 2.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		Sfx.play_3d(&"crush", BAYS[bay], -10.0, 0.6)
	return car


func _on_car_crushed(_car: Car, bay: int) -> void:
	cars[bay] = null
	if is_inside_tree():
		get_tree().create_timer(RESPAWN_DELAY).timeout.connect(func():
			if cars[bay] == null:
				spawn_car(bay))


# --- Gofers ------------------------------------------------------------------------

## Spawns Gofers until there is one per level of the "gofer" upgrade.
func sync_gofers() -> void:
	while gofers.size() < GameState.level(&"gofer"):
		var g := Gofer.new()
		g.name = "Gofer%d" % gofers.size()
		g.workshop = self
		add_child(g)
		g.home = Vector3(-4.4 + gofers.size() * 0.8, 0, 6.8)
		g.global_position = g.home
		g.rotation.y = PI
		gofers.append(g)


func gofer_drop_point() -> Vector3:
	return chute.global_position + chute.global_basis * Vector3(0, 0, 1.75)


## True if a floor position is under one of the bay cars, where a Gofer can't reach.
func is_inside_car_footprint(pos: Vector3) -> bool:
	for i in BAYS.size():
		if cars[i] == null:
			continue
		var b: Vector3 = BAYS[i]
		if absf(pos.x - b.x) < 1.05 and absf(pos.z - b.z) < 2.2:
			return true
	return false


# --- Save / load ----------------------------------------------------------------------

func get_save_state() -> Dictionary:
	var bays := []
	for c in cars:
		bays.append(c.save_state() if c != null and is_instance_valid(c) and not c.is_crushed else null)
	var loose := []
	for p in get_tree().get_nodes_in_group(&"loose_parts"):
		if p.consumed or not is_instance_valid(p):
			continue
		var pos: Vector3 = p.global_position
		var q: Quaternion = p.global_basis.get_rotation_quaternion()
		if p.held:
			pos = player.global_position + Vector3(0, 1.0, 0)
		loose.append({"car": String(p.car_def_id), "part": String(p.def.id),
			"pos": [pos.x, pos.y, pos.z], "rot": [q.x, q.y, q.z, q.w]})
	return {"player": player.get_save_state(), "bays": bays, "loose": loose}


func _restore_world(w: Dictionary) -> void:
	var bays: Array = w.get("bays", [])
	for i in BAYS.size():
		var b = bays[i] if i < bays.size() else null
		if b == null:
			spawn_car(i, [], null, false)
		else:
			spawn_car(i, b.get("removed", []), Color.html(b.get("color", "8c3829")), false)
	for l in w.get("loose", []):
		var cd := car_def(StringName(l.car))
		var pd := cd.get_part(StringName(l.part))
		if pd == null:
			continue
		var p := Part.create(pd, CAR_COLORS[0], cd.id)
		add_child(p)
		p.global_position = Vector3(l.pos[0], l.pos[1], l.pos[2])
		p.quaternion = Quaternion(l.rot[0], l.rot[1], l.rot[2], l.rot[3])
		p.make_loose()
	if w.has("player"):
		player.apply_save_state(w.player)


func new_game() -> void:
	GameState.delete_save()
	GameState.reset()
	Prop.clear()
	get_tree().reload_current_scene()


# --- Room ------------------------------------------------------------------------------

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.03, 0.025)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.5, 0.4)
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.fog_enabled = true
	env.fog_light_color = Color(0.32, 0.29, 0.22)
	env.fog_density = 0.035
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _build_room() -> void:
	var W := 10.0
	var D := 8.0
	var H := 5.0
	Greybox.solid(self, Vector3(0, -0.1, 0), Vector3(W * 2, 0.2, D * 2), CONCRETE)
	Greybox.solid(self, Vector3(0, H + 0.1, 0), Vector3(W * 2, 0.2, D * 2), Color(0.2, 0.19, 0.17))
	# Walls: pale upper, painted lower band.
	for w in [[Vector3(0, H / 2, -D - 0.1), Vector3(W * 2, H, 0.2)], [Vector3(0, H / 2, D + 0.1), Vector3(W * 2, H, 0.2)],
			[Vector3(-W - 0.1, H / 2, 0), Vector3(0.2, H, D * 2)], [Vector3(W + 0.1, H / 2, 0), Vector3(0.2, H, D * 2)]]:
		Greybox.solid(self, w[0], w[1], WALL_UPPER)
		var band_size: Vector3 = w[1] + Vector3(0.02, 0, 0.02)
		band_size.y = 1.3
		Greybox.box_mesh(self, Vector3(w[0].x, 0.65, w[0].z), band_size, WALL_LOWER)
	# Roller doors behind each bay. They don't open.
	for x in [-6.0, 0.0, 6.0]:
		for i in 14:
			var shade := Color(0.5, 0.52, 0.5) if i % 2 == 0 else Color(0.44, 0.46, 0.44)
			Greybox.box_mesh(self, Vector3(x, 0.12 + i * 0.25, -D + 0.05), Vector3(3.2, 0.25, 0.08), shade)
		Greybox.box_mesh(self, Vector3(x, 3.7, -D + 0.12), Vector3(3.6, 0.35, 0.25), Color(0.25, 0.25, 0.24))
		Greybox.box_mesh(self, Vector3(x - 1.7, 1.75, -D + 0.08), Vector3(0.12, 3.5, 0.15), Color(0.6, 0.5, 0.1))
		Greybox.box_mesh(self, Vector3(x + 1.7, 1.75, -D + 0.08), Vector3(0.12, 3.5, 0.15), Color(0.6, 0.5, 0.1))
	# Bay lines and oil stains.
	var yellow := Color(0.75, 0.6, 0.12)
	for b in BAYS:
		for sx in [-1.5, 1.5]:
			Greybox.box_mesh(self, b + Vector3(sx, 0.005, 0), Vector3(0.1, 0.01, 5.4), yellow)
		Greybox.box_mesh(self, b + Vector3(0, 0.006, 0.3), Vector3(1.3, 0.01, 1.1), Color(0.2, 0.19, 0.17))
	# High windows letting in flat daylight.
	for z in [-5.0, -1.0, 3.0]:
		for x in [-W + 0.02, W - 0.02]:
			Greybox.box_mesh(self, Vector3(x, 3.9, z), Vector3(0.04, 0.9, 2.2), Color(0.82, 0.86, 0.9), 1.4)
	# Fluorescent fixtures and their lights.
	for x in [-6.0, 0.0, 6.0]:
		for z in [-3.0, 3.5]:
			Greybox.box_mesh(self, Vector3(x, H - 0.25, z), Vector3(0.25, 0.08, 2.4), Color(0.3, 0.3, 0.3))
			Greybox.box_mesh(self, Vector3(x, H - 0.3, z), Vector3(0.12, 0.05, 2.3), Color(1.0, 0.95, 0.8), 3.0)
			var light := OmniLight3D.new()
			light.position = Vector3(x, H - 0.6, z)
			light.light_color = Color(1.0, 0.9, 0.68)
			light.light_energy = 1.4
			light.omni_range = 8.5
			light.omni_attenuation = 1.2
			light.shadow_enabled = (z < 0.0)
			add_child(light)


func _build_props() -> void:
	var D := 8.0
	var W := 10.0
	# The Chute on the front wall, facing into the room.
	chute = Chute.new()
	chute.name = "Chute"
	add_child(chute)
	chute.position = Vector3(-6.5, 0, D)
	chute.rotation.y = PI
	var chute_light := OmniLight3D.new()
	chute_light.position = Vector3(-6.5, 3.2, D - 1.6)
	chute_light.light_color = Color(1.0, 0.75, 0.45)
	chute_light.light_energy = 1.2
	chute_light.omni_range = 4.0
	add_child(chute_light)
	# Quota board.
	var board := WorkshopProps.QuotaBoard.new()
	board.name = "QuotaBoard"
	add_child(board)
	board.position = Vector3(-1.5, 2.3, D - 0.02)
	board.rotation.y = PI
	# Time clock.
	var clock := WorkshopProps.TimeClock.new()
	clock.name = "TimeClock"
	add_child(clock)
	clock.position = Vector3(1.8, 1.45, D - 0.02)
	clock.rotation.y = PI
	Greybox.box_mesh(self, Vector3(2.4, 1.3, D - 0.05), Vector3(0.35, 0.8, 0.06), Color(0.5, 0.45, 0.35))  # card rack
	# Front-right workbench with the catalogue terminal.
	Greybox.solid(self, Vector3(6.5, 0.45, D - 0.5), Vector3(2.6, 0.9, 0.9), WOOD)
	shop_terminal = WorkshopProps.ShopTerminal.new()
	shop_terminal.name = "ShopTerminal"
	add_child(shop_terminal)
	shop_terminal.position = Vector3(6.5, 0.9, D - 0.55)
	shop_terminal.rotation.y = PI
	# Right wall bench: radio, kettle, mugs, calendar.
	Greybox.solid(self, Vector3(W - 0.5, 0.45, 2.5), Vector3(0.9, 0.9, 3.2), WOOD)
	Greybox.box_mesh(self, Vector3(W - 0.5, 1.02, 1.6), Vector3(0.25, 0.22, 0.45), Color(0.25, 0.2, 0.15))  # radio
	Greybox.box_mesh(self, Vector3(W - 0.38, 1.02, 1.6), Vector3(0.02, 0.15, 0.3), Color(0.7, 0.65, 0.5), 0.6)
	Greybox.box_mesh(self, Vector3(W - 0.5, 1.03, 3.1), Vector3(0.18, 0.26, 0.18), Color(0.85, 0.85, 0.82))  # kettle
	for i in 3:
		Greybox.box_mesh(self, Vector3(W - 0.4, 0.96, 2.4 + i * 0.15), Vector3(0.08, 0.1, 0.08), [Color(0.7, 0.2, 0.2), Color(0.9, 0.9, 0.85), Color(0.2, 0.4, 0.6)][i])
	Greybox.box_mesh(self, Vector3(W - 0.02, 2.2, 2.5), Vector3(0.02, 0.9, 0.65), Color(0.95, 0.93, 0.88))  # calendar
	var cal := Greybox.label(self, "DECEMBER\n\n16", Vector3(W - 0.04, 2.25, 2.5), 0.005, Color(0.6, 0.1, 0.1), 32)
	cal.rotation.y = -PI / 2
	# Left wall: the parts shelf (where the next area's door will be) and a workbench.
	for y in [0.4, 1.2, 2.0, 2.8]:
		Greybox.solid(self, Vector3(-W + 0.4, y, -4.0), Vector3(0.7, 0.06, 3.6), STEEL)
	for z in [-5.8, -2.2]:
		Greybox.solid(self, Vector3(-W + 0.4, 1.5, z), Vector3(0.7, 3.0, 0.08), STEEL)
	for i in 7:
		Greybox.box_mesh(self, Vector3(-W + 0.4, 0.55 + (i % 3) * 0.8, -5.4 + i * 0.5), Vector3(0.45, 0.25, 0.35), Color(0.55, 0.45, 0.3).darkened(i * 0.05))
	Greybox.solid(self, Vector3(-W + 0.5, 0.45, 3.0), Vector3(0.9, 0.9, 3.0), WOOD)
	Greybox.box_mesh(self, Vector3(-W + 0.02, 1.8, 3.0), Vector3(0.02, 1.2, 2.6), Color(0.35, 0.33, 0.28))  # pegboard
	for i in 6:
		Greybox.box_mesh(self, Vector3(-W + 0.06, 1.6 + (i % 2) * 0.4, 2.0 + i * 0.4), Vector3(0.03, 0.3, 0.04), Color(0.65, 0.65, 0.68))
	# The wall clock that always reads 7:58.
	Greybox.box_mesh(self, Vector3(0, 4.25, -D + 0.04), Vector3(0.7, 0.7, 0.06), Color(0.92, 0.9, 0.84))
	var wc := Greybox.label(self, "7:58", Vector3(0, 4.25, -D + 0.08), 0.008, Color(0.1, 0.1, 0.1), 48)
	wc.name = "WallClock"
	# A tyre stack and an oil drum for scale.
	for i in 3:
		var t := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.33
		cm.bottom_radius = 0.33
		cm.height = 0.22
		cm.radial_segments = 12
		t.mesh = cm
		t.material_override = Greybox.mat(Color(0.12, 0.12, 0.13))
		t.position = Vector3(8.6, 0.11 + i * 0.22, -6.6)
		add_child(t)
	Greybox.solid(self, Vector3(-8.7, 0.45, 6.8), Vector3(0.6, 0.9, 0.6), Color(0.2, 0.32, 0.5))
