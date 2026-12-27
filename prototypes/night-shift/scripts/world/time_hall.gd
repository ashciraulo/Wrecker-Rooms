class_name TimeHall
extends Node3D
## The centre shutter backs onto a corridor that cannot fit behind the Workshop.
## Walking out takes the worker back to the same length of carpet, but turning
## around always leads to the bays. The clock numbers count visits, not time.
var gate: StaticBody3D
var signs: Array[Label3D] = []
var workshop: Workshop
var opened := false
var looping := false

func _ready():
	workshop = get_parent()
	var stone := Art.make("wall_scuffs",Color("bea467"),{"scale":.65,"world":true})
	var carpet := Art.make("seat_fabric",Color("836340"),{"scale":1.25,"world":true})
	Art.solid(self,Vector3(0,-.1,-33),Vector3(3.2,.2,50),carpet)
	Art.solid(self,Vector3(0,3.46,-33),Vector3(3.2,.2,50),Art.surface("ceiling"))
	Art.solid(self,Vector3(0,1.7,-58),Vector3(3.2,3.4,.2),stone)
	for side in [-1,1]:
		Art.solid(self,Vector3(1.7*side,1.7,-33),Vector3(.2,3.4,50),stone)
		Art.box(self,Vector3(1.58*side,.1,-33),Vector3(.04,.2,50),Art.surface("wood"))
	for i in 12:
		var z := -10.0-4*i
		Art.box(self,Vector3(0,3.31,z),Vector3(.58,.08,1.55),Art.surface("tube"))
		var lamp := OmniLight3D.new()
		add_child(lamp)
		lamp.position = Vector3(0,3,z)
		lamp.omni_range = 5.3
		lamp.light_energy = .94
		lamp.light_color = Color("ffe7ab")
		lamp.add_to_group(&"area_lights")
		var side := 1 if i%2==0 else -1
		Art.box(self,Vector3(1.54*side,1.14,z),Vector3(.1,2.28,1.26),Art.surface("wood"))
		Art.box(self,Vector3(1.46*side,1,z+.37),Vector3(.13,.05,.18),Art.surface("steel"))
		var label := Greybox.label(self,"7:58",Vector3(1.483*side,1.68,z),.006,Color("fff3d7"),42)
		label.rotation.y = -side*PI/2
		signs.append(label)
		if i%2==1:
			Art.box(self,Vector3(0,2.8,z),Vector3(1.55,.39,.09),Art.paint(Color("255344")))
			Greybox.label(self,"EXIT     ↑",Vector3(0,2.8,z+.052),.006,Color("fff0cc"),41)
	gate = Art.solid(self,Vector3(0,1.75,-7.94),Vector3(3.2,3.5,.08),Art.surface("roller_door"))
	Art.box(gate,Vector3(0,-1.7,.05),Vector3(3.2,.08,.1),Art.surface("rubber"))
	Art.box(gate,Vector3(0,-1.28,.07),Vector3(.3,.04,.05),Art.surface("steel"))


func _physics_process(dt: float):
	if not workshop.player:
		return
	var p := workshop.player
	if not opened and (GameState.tour or GameState.get_stat(&"delivered")>0):
		opened = true
		Sfx.play_3d(&"car_rise",gate.position,-4,.57)
	if opened:
		gate.position.y = move_toward(gate.position.y,5.32,dt*1.12)
	if workshop.player_area()!=&"workshop":
		return
	var z := p.global_position.z
	if z < -32:
		p.global_position.z += 16
		looping = true
		Prop.event("long_hall")
		for i in signs.size():
			signs[i].text = "DAY %02d" % (GameState.day+1)
		Sfx.play_3d(&"building_creak",Vector3(0,1,-12),-7,.7)
	if looping and z>-8:
		looping = false
		for label in signs:
			label.text = "7:58"
