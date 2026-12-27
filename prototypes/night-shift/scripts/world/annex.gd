class_name Annex
extends WreckArea
## Two incompatible rooms behind adjacent doors. Both occupy the same plot on the plans.
## The service aisle repeats beyond the last bay. Workstations stay in the central section.

var train: Node3D
var terminal: bool
var ceiling_height: float
var lamps: Array[OmniLight3D] = []
var signs: Array[Label3D] = []
var terminals: Array[Node3D] = []
var witness: Node3D
var last_count := -1
var elapsed := 0.0
var crossed := 0
const BAYS_X := [-12,0,12]
const GATES := [2,0,1]
const FILES := [0,2,1]

func _init(is_terminal := false):
	terminal = is_terminal
	area_id = &"departures" if terminal else &"records"
	display_name = "Departures" if terminal else "Records"
	stat_prefix = String(area_id)
	origin = Vector3(600 if terminal else -600,0,0)
	extent = Vector2(52,18)
	ceiling_height = 8.4 if terminal else 3.18
	key_id = StringName(stat_prefix+"_key")
	gofer_upgrade = &"annex_gofer"
	arrive_pos = Vector3(0,.05,13.2)
	car_mix = {&"line_saloon":.75,&"line_ute":.25} if terminal else {&"old_saloon":.72,&"old_ute":.28}
	car_colors = [Color("677782"),Color("a7ad9e")] if terminal else [Color("9c8057"),Color("baad7d")]
	grade = {"shadow_tone":Vector3(.76,.89,1.02),"highlight_tone":Vector3(.87,1,1.05),"saturation":.67} if terminal else {"shadow_tone":Vector3(.91,.93,.68),"highlight_tone":Vector3(1.11,1.02,.73),"saturation":1.13}
	for z in [-7,6]:
		for x in BAYS_X:
			bays.append({"pos":Vector3(x,0,z),"yaw":PI/2 if z<0 else -PI/2})


func _make_environment() -> Environment:
	var e := super()
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_depth_begin = 3
	e.fog_depth_end = 32 if terminal else 26
	e.fog_light_color = Color("8399a2") if terminal else Color("8c7b47")
	e.fog_light_energy = .78
	e.ambient_light_color = Color("c5d7e7") if terminal else Color("ffe1a4")
	e.ambient_light_energy = .43
	e.background_color = e.fog_light_color
	return e


func _build():
	var h := ceiling_height
	var wall := Art.make("tile_wall",Color("819198"),{"scale":.75,"world":true}) if terminal else Art.make("wall_scuffs",Color("d6b76f"),{"scale":.64,"world":true})
	var floor_mat := Art.make("tile_floor",Color("849597"),{"scale":.42,"world":true}) if terminal else Art.make("seat_fabric",Color("987540"),{"scale":.85,"world":true})
	Art.solid(self,Vector3(0,-.11,0),Vector3(108,.22,36),floor_mat)
	Art.box(self,Vector3(0,h+.06,0),Vector3(108,.12,36),Art.surface("ceiling"))
	for sign_z in [-1,1]:
		Art.solid(self,Vector3(0,h/2,17.8*sign_z),Vector3(108,h,.2),wall)
		Art.solid(self,Vector3(53*sign_z,h/2,0),Vector3(.2,h,36),wall)
	for i in range(-4,5):
		var x := i*12.0
		for z in [-12,-4,4,12]:
			_fixture(x,z)
		for z in [-7,6]:
			for side in [-1,1]:
				Art.box(self,Vector3(x+side*2.2,.012,z),Vector3(.06,.015,6.8),Art.surface("yellow_line"))
			if terminal:
				_platform(x+5.9,z,wall)
			else:
				_stacks(x+5.9,z,wall)
		if terminal:
			Art.box(self,Vector3(x,4.2,-17.58),Vector3(11.65,6.2,.1),Art.surface("window"))
			Art.box(self,Vector3(x,2.75,-17.46),Vector3(12,.12,.13),Art.surface("steel_dark"))
		else:
			Art.solid(self,Vector3(x+3,1.6,-15),Vector3(.22,3.2,5.6),wall)
			Art.box(self,Vector3(x,1.1,-17.6),Vector3(1.2,2.2,.14),Art.surface("wood"))
			Greybox.label(self,"STAFF ONLY",Vector3(x,1.62,-17.51),.0035,Color("efe3ca"),32)
		if i>=-1 and i<=1:
			_station(i+1,x)
	# A broad, uninterrupted cross-aisle connects both rows to the return door.
	add_hub(Vector3(7,0,17.5),PI)
	var door := AreaDoor.new()
	door.workshop = workshop
	door.label_text = "WORKSHOP"
	door.prompt_text = "[E] Return to Workshop and Chute"
	door.target_pos = Workshop.threshold(area_id)
	door.target_yaw = PI/2
	add_child(door)
	door.position = Vector3(0,0,17.55)
	door.rotation.y = PI
	sign_board("01     WORKSHOP     /     ALL RETURNS",Vector3(0,2.6,17.3),PI,4.7)
	AuditorClue.place(self,stat_prefix,"The timetable only lists arrivals. Somebody filed my departure under scrap. R." if terminal else "Drawer 758 holds my original contract. I signed for one shift. They copied the signature. R.",Vector3(-1.35,1.37,17.66),PI)
	witness = Node3D.new()
	add_child(witness)
	var black := Greybox.mat(Color("101316"))
	for side in [-1,1]:
		Art.box(witness,Vector3(.14*side,.75,0),Vector3(.16,1.5,.19),black)
		Art.box(witness,Vector3(.34*side,1.32,0),Vector3(.11,1.94,.16),black)
	Art.box(witness,Vector3(0,1.85,0),Vector3(.57,1.07,.3),black)
	Art.cylinder(witness,Vector3(.09,2.56,0),.155,.42,black,8)
	witness.position = Vector3(-6,0,-1)
	witness.hide()
	if terminal:
		_build_train()
	refresh()


# A service passes the sealed windows after every successful boarding call.
func _build_train():
	train = Node3D.new()
	add_child(train)
	train.hide()
	var paint := Art.paint(Color("173442"), "painted_metal")
	var glass := Greybox.mat(Color("ffd384"), 1.5, false)
	var black := Greybox.mat(Color("131619"))
	for car in range(-1,2):
		var x := float(car)*13.0
		Art.box(train, Vector3(x,3,0), Vector3(12.86,3.75,.08), paint)
		Art.box(train, Vector3(x,2.3,.05), Vector3(12.86,.14,.03), Art.surface("yellow_line"))
		for pane in range(-3,4):
			var center := Vector3(x+pane*1.7,3.43,.06)
			Art.box(train, center, Vector3(1.49,1.45,.03), glass)
			if car == 0 and pane == 0:
				Art.box(train,center+Vector3(0,-.39,.03),Vector3(.49,.67,.02),black)
				Art.cylinder(train,center+Vector3(0,.14,.065),.146,.37,black,8)
		Greybox.label(train, "07:58    WORKSHOP", Vector3(x,1.85,.08), .009, Color("ffda94"), 36)


func call_train():
	if not terminal:
		return
	train.position = Vector3(54,0,-17.3)
	train.show()
	Sfx.play_3d(&"car_rise", terminals[wanted()].global_position, -5, .58)
	var tw := create_tween()
	tw.tween_property(train,"position:x",0.0,3.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_interval(3.0)
	tw.tween_property(train,"position:x",-54.0,4.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(train.hide)


func _fixture(x: float,z: float):
	var y := 4.8 if terminal else 3.1
	var tube := Art.surface("tube",Color("e8fdff") if terminal else Color("ffe8b4"))
	for offset in [-4,0,4]:
		Art.box(self,Vector3(x+offset,y,z),Vector3(2.3,.08,.57),Art.surface("steel_dark"))
		Art.box(self,Vector3(x+offset,y-.053,z),Vector3(2.18,.028,.48),tube)
		if terminal:
			Art.box(self,Vector3(x+offset,6.6,z),Vector3(.045,3.6,.045),Art.surface("steel_dark"))
	if absf(x)>24:
		return
	var light := OmniLight3D.new()
	add_child(light)
	light.position = Vector3(x,y-.22,z)
	light.light_color = Color("c9efff") if terminal else Color("ffe4a3")
	light.omni_range = 10 if terminal else 8
	light.light_energy = 1.55 if terminal else 1.28
	light.add_to_group(&"area_lights")
	lamps.append(light)


func _stacks(x,z,wall):
	Art.solid(self,Vector3(x,1.59,z),Vector3(.26,3.18,7.8),wall)
	for d in [-1,1]:
		Art.box(self,Vector3(x+.15*d,.09,z),Vector3(.05,.18,7.8),Art.surface("wood"))
		for i in [-1,0,1]:
			var loc := Vector3(x+.55*d,1,z+i*1.05)
			Art.solid(self,loc,Vector3(.75,2,.96),Art.paint(Color("6d7153"),"painted_metal"))
			for row in 4:
				var p := loc+Vector3(.38*d,row*.46-.69,0)
				Art.box(self,p,Vector3(.04,.05,.33),Art.surface("steel_dark"))
				Art.box(self,p+Vector3(0,.115,0),Vector3(.04,.08,.19),Art.surface("cardboard"))


func _platform(x,z,wall):
	Art.solid(self,Vector3(x,4.2,z),Vector3(.83,8.4,.83),wall)
	Art.box(self,Vector3(x,2.05,z),Vector3(.9,.43,.9),Art.paint(Color("105865"),"painted_metal"))
	for d in [-1,1]:
		var row := Vector3(x,.43,z+2.33*d)
		Art.solid(self,row,Vector3(3.3,.14,.56),Art.surface("steel_dark"))
		for k in range(-2,3):
			var p := row+Vector3(k*.67,0,0)
			Art.box(self,p+Vector3(0,.34,-.25*d),Vector3(.6,.63,.12),Art.paint(Color("266875"),"seat_fabric"))
			Art.box(self,p+Vector3(0,-.23,0),Vector3(.06,.45,.34),Art.surface("steel"))


func sign_board(text: String,pos: Vector3,yaw: float,width: float) -> Label3D:
	var plate := Art.box(self,pos,Vector3(width,.56,.11),Art.surface("plastic_dark"))
	plate.rotation.y = yaw
	var label := Greybox.label(self,text,pos+plate.basis.z*.063,.006,Color("ffe08d"),42,width-.24)
	label.rotation.y = yaw
	return label


func _station(index: int,x: float):
	var pos := Vector3(x,0,-12)
	var pad := Art.solid(self,pos+Vector3.UP*.58,Vector3(1.4,1.16,.65),Art.surface("steel_dark"))
	pad.set_meta("interact_target",Stamp.new(self,index))
	Art.box(self,pos+Vector3.UP*1.22,Vector3(.48,.15,.38),Art.surface("hazard"))
	terminals.append(pad)
	signs.append(sign_board("",pos+Vector3.UP*2.36,0,4.2))
	for side in [-1,1]:
		Art.box(self,pos+Vector3(side*1.72,1.15,0),Vector3(.05,2.3,.06),Art.surface("steel"))


func counter() -> int:
	return GameState.get_stat(StringName(stat_prefix+"_verified"))


func wanted() -> int:
	return (GATES if terminal else FILES)[counter()%3]


func refresh():
	last_count = counter()
	for i in 3:
		var active := i==wanted() and last_count<3
		signs[i].text = ("GATE  %02d" if terminal else "FILE  %02d")%[i+1] + ("    /    CALLING" if active else "    /    CLOSED")
		signs[i].modulate = Color("fff3ab") if active else Color("82948e")


func _on_player_inside(inside: bool):
	if inside:
		refresh()
		elapsed = 0
		Prop.event("enter_"+stat_prefix)
	else:
		witness.hide()


func _physics_process(dt: float):
	if not player_inside:
		return
	elapsed += dt
	var p := workshop.player
	var loc := to_local(p.global_position)
	if absf(loc.x)>30:
		p.global_position.x -= signf(loc.x)*60
		crossed += 1
		Prop.event("repeat_"+stat_prefix)
		# Keep objects dropped beyond the seam reachable for players and robots.
		for part in get_tree().get_nodes_in_group(&"loose_parts"):
			if not part.held and owns_point(part.global_position) and absf(to_local(part.global_position).x)>29:
				part.global_position.x -= signf(to_local(part.global_position).x)*60
	if elapsed>8 and elapsed<22 and not GameState.flags.get("seen."+stat_prefix,false):
		witness.show()
		if p.camera.is_position_in_frustum(witness.global_position+Vector3.UP) and elapsed>9:
			GameState.flags["seen."+stat_prefix] = true
			elapsed = 21.35
	elif elapsed>=22:
		witness.hide()
	if terminal:
		for i in lamps.size():
			lamps[i].light_energy = 1.5-.84*maxf(0,sin(elapsed*.7-i*.31)) if not GameState.is_time_up() else lamps[i].light_energy


func gofer_route(from: Vector3,dest: Vector3) -> Array[Vector3]:
	var a := to_local(from)
	var d := to_local(dest)
	var out: Array[Vector3] = []
	for point in [a,d]:
		var x: float = point.x
		if absf(point.z)>2 and absf(fposmod(x+6,12)-6)<1.25:
			x += 2.65
		var turn := to_global(Vector3(x,0,0))
		if point==a:
			out.append(to_global(Vector3(x,0,a.z)))
			out.append(turn)
		else:
			out.append(turn)
			out.append(to_global(Vector3(x,0,d.z)))
	out.append(dest)
	return out


class Stamp extends RefCounted:
	var area: Annex
	var index: int

	func _init(room: Annex,slot: int):
		area = room
		index = slot

	func get_prompt(_p):
		if area.counter()>=3:
			return "Your departure was recorded yesterday."
		if index!=area.wanted():
			return "Closed. Report to %02d." % (area.wanted()+1)
		var need: int = [1,10,23][area.counter()]
		if GameState.get_stat(area.stat_prefix+"_crushed")<need:
			return "Requires %d cleared shells here" % need
		return "[E] Validate boarding pass" if area.terminal else "[E] Stamp the file"

	func interact(p):
		if GameState.shift_active and get_prompt(p).begins_with("[E]"):
			area.call_train()
			GameState.bump_stat(area.stat_prefix+"_verified")
			Sfx.play_2d(&"clock_punch")
			area.refresh()
			Prop.event(area.stat_prefix+"_stamp_"+str(area.counter()))
