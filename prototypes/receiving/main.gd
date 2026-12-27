extends Node3D

const Shift = preload("res://shift.gd")
const Workshop = preload("res://workshop.gd")
var world = Workshop.new()
var sound = preload("res://audio.gd").new()
var s = Shift.new()
var player := CharacterBody3D.new()
var camera := Camera3D.new()
var hud := Control.new()
var hands := []
var mode := "title"
var saved = null
var focus = null
var glow := StandardMaterial3D.new()
var progress := 0.0
var prompt := ""
var speech := ""
var speech_time := 0.0
var receipt_time := 0.0
var change_time := 0.0
var sight_time := 0.0
var bolts = preload("res://bolts.gd").new()
var load_view
var working := false
var kick := 0.0
var flash := ""
var flash_time := 0.0
var toss_requested := 0
var stride := 0.0
var step := 0
const TOOLS = ["single","dual","ratchet"]
var save_path := Shift.PATH
var save_error := false
var targets := []
var confirm_from := "title"
var aim_id := -1
var use_requested := false

func _ready():
	var keys := {"forward":KEY_W,"back":KEY_S,"left":KEY_A,"right":KEY_D,"use":KEY_E,
			"run":KEY_SHIFT,"recover":KEY_R,"drop":KEY_Q,"manifest":KEY_TAB,"pause":KEY_ESCAPE}
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = keys[key]
		InputMap.add_action(key)
		InputMap.action_add_event(key,event)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	InputMap.add_action("strip")
	InputMap.action_add_event("strip",click)
	add_child(world)
	add_child(sound)
	world.build()
	world.details()
	add_child(player)
	var c := CollisionShape3D.new()
	c.shape = CapsuleShape3D.new()
	c.shape.radius = .32
	c.shape.height = 1.76
	player.add_child(c)
	c.position.y = .88
	player.add_child(camera)
	camera.fov = 71
	camera.near = .035
	for side in [1,-1]:
		hands.append(world.hand(camera,side))
	hands.append(world.hand(camera,1,true))
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.albedo_color = Color(1,.76,.14,.13)
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var filter := ColorRect.new()
	filter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	filter.material = ShaderMaterial.new()
	filter.material.shader = preload("res://patina.gdshader")
	add_child(filter)
	filter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.draw.connect(draw_hud)
	saved = Shift.restore(save_path)
	world.populate(s)
	bolts.build(world,s)
	player.position = Vector3(0,.01,5.8)
	player.rotation.y = .48
	camera.position.y = 1.6
	camera.rotation.x = -.19
	world.shutters[1].position.y = 4.6
	menu("title")

func menu(next):
	if next=="confirm":
		confirm_from = mode
	mode = next
	toss_requested = 0
	if load_view:
		load_view.visible = mode=="play"
	for id in s.loose:
		world.parts[id].freeze = mode!="play"
	use_requested = false
	progress = 0
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if mode=="play" else Input.MOUSE_MODE_VISIBLE
	for hand in hands:
		hand.visible = mode=="play" and (hand==hands[0] or s.tool=="dual")
	hud.queue_redraw()

func start(resume=false):
	s = saved if resume else Shift.new()
	for node in world.parts.values():
		if is_instance_valid(node) and node is RigidBody3D:
			node.queue_free()
	focus = null
	show_load()
	world.scale_display.text = "$0"
	flash_time = 0
	world.populate(s)
	bolts.build(world,s)
	player.position = Vector3(0,.01,5.8)
	player.rotation.y = .48
	camera.rotation.x = -.19
	world.figure.hide()
	world.shutters[0].position.y = 1.8
	world.shutters[1].position.y = 1.8
	sight_time = 0
	speech_time = 0
	receipt_time = 0
	change_time = 4 if s.changing() else 0
	menu("play")
	if not resume:
		world.shutters[1].position.y = 4.6
		sound.play("door")
		say("Entry locked. I’ve sorted your clock-in. Aim at a wheel and hold LMB to undo its bolts.",7)
	elif s.changing():
		speech_time = 3
		speech = "Lot two is already signed."
	checkpoint()

func _notification(what):
	if what==NOTIFICATION_WM_CLOSE_REQUEST and mode=="play":
		checkpoint()

func checkpoint():
	save_error = not s.save(save_path)
	saved = s

func say(line,seconds):
	speech = line
	speech_time = seconds
	sound.play("pa")

func _input(event):
	if mode!="play" and event is InputEventMouseMotion:
		hud.queue_redraw()
	if event is InputEventMouseMotion and mode=="play":
		player.rotate_y(-event.relative.x*.0023)
		camera.rotation.x = clampf(camera.rotation.x-event.relative.y*.0023,-1.48,1.42)
	if mode=="play" and event.is_action_released("strip") and working:
		checkpoint()
	if event.is_action_pressed("pause"):
		if mode=="play":
			checkpoint()
			menu("pause")
		elif mode in ["pause","store","confirm"]:
			menu("play" if mode!="confirm" else confirm_from)
	elif mode=="play":
		if event.is_action_pressed("use"):
			use_requested = true
		if event.is_action_pressed("recover"):
			for id in s.loose:
				recover(id)
		if event.is_action_pressed("drop"):
			toss_requested = 1
		if event is InputEventMouseButton and event.pressed:
			if event.button_index==MOUSE_BUTTON_RIGHT:
				toss_requested = 2
			elif event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
				var available = TOOLS.filter(func(key): return key=="single" or key in s.bought)
				var direction = 1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -1
				equip(available[(available.find(s.tool)+direction)%available.size()])
		if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_1,KEY_2,KEY_3]:
			equip(TOOLS[event.keycode-KEY_1])
	elif event is InputEventMouseButton and event.pressed and event.button_index==1:
		for item in targets:
			if item[0].has_point(event.position):
				action(item[1])
				return
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ENTER:
			action({"title":"resume" if saved else "new","confirm":"new"}.get(mode,"back"))
		if mode=="store" and event.keycode in [KEY_1,KEY_2,KEY_3]:
			action(["dual","trolley","ratchet"][event.keycode-KEY_1])

func action(key):
	match key:
		"new": start()
		"resume": start(true)
		"quit": get_tree().quit()
		"confirm": menu("confirm")
		"cancel": menu(confirm_from)
		"back": menu("play")
		"dual","trolley","ratchet":
			if s.purchase(key):
				sound.play("cash")
				checkpoint()
			else:
				sound.play("tyre")
			hud.queue_redraw()

func trace(from,to,mask=3):
	var q := PhysicsRayQueryParameters3D.create(from,to,mask,[player.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(q).get("collider")

func mark(node,on):
	if is_instance_valid(node):
		for child in node.get_children():
			if child is MeshInstance3D:
				child.material_overlay = glow if on else null

func nearest():
	var best = null
	var dist := 2.55
	for id in s.loose:
		var b = world.parts[id]
		var d = camera.global_position.distance_to(b.position)
		if d<dist and trace(camera.global_position,b.position)==b:
			dist = d
			best = b
	return best

func equip(key):
	if key!="single" and key not in s.bought:
		return
	s.tool = key
	sound.play("pickup",-15)
	checkpoint()

func show_load():
	if is_instance_valid(load_view):
		load_view.free()
	load_view = null
	if s.cargo.is_empty():
		return
	var id = s.cargo.back()
	load_view = world.model(id)
	camera.add_child(load_view)
	load_view.position = Vector3(0,-.26,-.34)
	load_view.rotation.y = (-1.34 if id%2==0 else 1.34) if id%12<6 else 0.0
	if id%12==6:
		load_view.rotation.x = .75
	var scale_factor = .16 if id%12 in [4,5,6,7,8,9] else .34
	load_view.scale = Vector3.ONE*scale_factor
	load_view.create_tween().tween_property(load_view,"position:y",-.17,.15).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func toss(throwing):
	if s.cargo.is_empty():
		return
	var id = s.drop()
	var forward = -camera.global_basis.z
	var start = camera.global_position
	var pos = start+forward*.58-Vector3.UP*.18
	if trace(start,pos,1):
		pos = start
	var body = world.release(id,false,pos)
	body.add_collision_exception_with(player)
	body.linear_velocity = forward*(7.6 if throwing else 1.4)+Vector3.UP*(2.55 if throwing else .15)
	body.angular_velocity = Vector3(4,2,1)
	watch_impact(body,id)
	show_load()
	checkpoint()

func watch_impact(body,id):
	body.contact_monitor = true
	body.max_contacts_reported = 4
	body.body_entered.connect(sound_on_hit.bind(id),CONNECT_ONE_SHOT)

func work_part(hit,point,dt):
	aim_id = hit.get_meta("id")
	var need = s.requires_part(aim_id)
	bolts.select_bolts(world,aim_id,point,s.tool=="dual",need!="")
	var left = bolts.heads[aim_id].size()
	prompt = Shift.PARTS[aim_id%12]+"    /    "
	if need:
		prompt += "Remove "+need+" first"
		return
	prompt += "Hold LMB     ·     %d %s left"%[left,"bolt" if left==1 else "bolts"]
	if not bolts.selected:
		return
	var first = bolts.selected.front()
	progress = s.turn(aim_id,first)
	if not Input.is_action_pressed("strip"):
		return
	working = true
	var ticks = 8 if s.tool=="ratchet" else 4
	var released = false
	for index in bolts.selected:
		var head = bolts.heads[aim_id][index]
		var old = s.turn(aim_id,index)
		var done = s.wind(aim_id,index,dt)
		var t = 1.0 if done else s.turn(aim_id,index)
		bolts.pose(head,t)
		if index==first:
			progress = t
			if (old==0 or int(old*ticks)!=int(t*ticks)) and not done:
				sound.spatial("tick" if ticks==8 else "contact",head.global_position,-12,.9+t*.3)
		if done:
			bolts.pop(world,sound,aim_id,index)
			kick = 1
			released = true
	if released:
		if aim_id in s.loose:
			mark(hit,false)
			watch_impact(world.release(aim_id),aim_id)
			sound.spatial("thump",hit.global_position,-4)
			sound.spatial("release",hit.global_position,-11)
			flash = Shift.PARTS[aim_id%12]+"   •   $10"
			flash_time = .95
			progress = 0
			if s.loose.size()==1 and s.bank.is_empty() and s.cargo.is_empty():
				say("E to collect. Feed the yellow hopper, or see if you can land a throw.",5)
		checkpoint()

func payout(id,bonus,ordinal):
	var point = Vector3(0,1.55,-5.95)
	world.scale_display.text = "+$%d"%(40 if bonus else 10)
	sound.spatial("clank",point,-8,.76 if id%12<4 else 1.0)
	sound.spatial("cash",point,-6,1+ordinal*.11)
	var note = world.sign_text(world,"+$40   SHELL" if bonus else "+$10",0,1.55,-5.23,.21,"a2ffac")
	note.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	var tw = note.create_tween().set_parallel()
	tw.tween_property(note,"position:y",2.62,.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(note,"modulate:a",0,.3).set_delay(.55)
	tw.chain().tween_callback(note.queue_free)

func feed(thrown=-1):
	var items = [thrown] if thrown>=0 else s.cargo.duplicate()
	var before = s.bank.size()
	if not s.deposit(thrown):
		return
	receipt_time = 3.2

	for i in items.size():
		var id = items[i]
		var car = int(id/12)
		var model = world.model(id)
		world.add_child(model)
		model.scale = Vector3.ONE*(.32 if id%12 in [4,5,6,7,8,9] else .56)
		model.position = camera.global_position-camera.global_basis.z*.52-Vector3.UP*.24
		if thrown>=0:
			var body = world.parts[id]
			model.global_transform = body.global_transform.scaled_local(model.scale)
			world.parts.erase(id)
			body.queue_free()
		var tw = model.create_tween()
		tw.tween_interval(i*.21)
		tw.tween_property(model,"position",Vector3(0,1.65,-5.95),.08 if thrown>=0 else .28)
		var bonus = s.count_car(car)==12 and not items.slice(i+1).any(func(other): return int(other/12)==car)
		if bonus:
			var shell = world.shells[car%2]
			shell.set_meta("lower",true)
			sound.spatial("door",shell.position,-6,.72)
		tw.tween_callback(payout.bind(id,bonus,i))
		tw.tween_property(model,"position:y",.8,.22)
		tw.parallel().tween_property(model,"scale",Vector3.ONE*.02,.22)
		tw.tween_callback(model.queue_free)
	show_load()
	if s.changing():
		change_time = 5
		say("I saw you were busy, so I said yes for us. Lot two is signed.",4)
	elif s.bank.size()==48:
		say("Floor clear. Fleet Service is ready for you.",4)
	elif before<3 and s.bank.size()>=3:
		say("That’s enough for a second spanner. Try the tool store beside the hopper.",5)
	checkpoint()

func interact(dt):
	working = false
	progress = 0
	var origin := camera.global_position
	var q := PhysicsRayQueryParameters3D.create(origin,origin-camera.global_basis.z*2.65,3,[player.get_rid()])
	var result = get_world_3d().direct_space_state.intersect_ray(q)
	var hit = result.get("collider")
	if hit != focus:
		bolts.select_bolts(world,-1,origin,false,false)
		mark(focus,false)
		focus = hit
		progress = 0
		if hit and (hit.has_meta("id") or hit.has_meta("loose")):
			mark(hit,true)
	prompt = ""
	aim_id = -1
	var tag = hit.get_meta("tag","") if hit else ""
	var use = use_requested
	use_requested = false
	if tag=="hopper":
		prompt = "E    Feed hopper    /    +$%d"%(s.cargo.size()*10) if s.cargo else "Hopper    /    Empty load"
		if use:
			feed()
		return
	if tag=="desk":
		prompt = "E    Tool store"
		if use:
			menu("store")
		return
	if tag=="door" and "door" not in s.bought:
		prompt = "Fleet Service    /    Clear both lots" if s.bank.size()<48 else "E    Open Fleet Service    $200"
		if use and s.purchase("door"):
			checkpoint()
			sound.play("door")
		return
	if tag=="entry" or tag=="clock":
		prompt = "Shift active    /    Entry locked"
	if hit and hit.has_meta("id"):
		work_part(hit,result.position,dt)
	var loose = hit if hit and hit.has_meta("loose") else nearest()
	if loose:
		var id = loose.get_meta("loose")
		if progress==0:
			prompt += ("      •      " if prompt else "")+("Load full" if s.cargo.size()==s.capacity() else "E    Pick up "+Shift.PARTS[id%12])
		if use and s.collect(id):
			world.parts.erase(id)
			loose.queue_free()
			show_load()
			sound.play("pickup")
			checkpoint()

func sound_on_hit(_body,id):
	if id in world.parts:
		sound.spatial("tyre" if id%12<4 else "clank",world.parts[id].position,-6)

func recover(id):
	var b = world.parts[id]
	b.position = world.tray(id)
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	b.sleeping = false

func _physics_process(dt):
	if mode!="play":
		return
	var axis := Input.get_vector("left","right","forward","back")
	var speed = 6.4 if Input.is_action_pressed("run") else 4.0
	if not "trolley" in s.bought and s.cargo:
		speed *= .64 if s.cargo.any(func(id): return id%12==11) else .9
	var move = player.basis*Vector3(axis.x,0,axis.y)*speed
	player.velocity = move+Vector3.DOWN*2
	player.move_and_slide()
	stride += player.get_position_delta().length()
	if int(stride/1.8)!=step:
		step = int(stride/1.8)
		sound.play("step",-18)
	if toss_requested:
		toss(toss_requested==2)
		toss_requested = 0
	for id in s.loose.duplicate():
		var b = world.parts[id]
		if abs(b.position.x)<1.1 and abs(b.position.z+5.95)<.63 and b.position.y<1.73 and b.position.y>1.2:
			feed(id)
			continue
		if b.position.y < -.5 or abs(b.position.x)>5.85 or abs(b.position.z)>8.9 or (b.sleeping and b.position.y>.55):
			recover(id)
	interact(dt)
	camera.fov = move_toward(camera.fov,58 if working else 71,dt*47)
	kick = move_toward(kick,0,dt*6)
	flash_time -= dt
	if load_view:
		load_view.visible = not working
		load_view.rotation.z = .03*sin(stride*3.49)
	for i in hands.size():
		var hand = hands[i]
		hand.visible = (not load_view or working) and (i==2 if s.tool=="ratchet" else (i==0 or s.tool=="dual"))
		if not hand.visible:
			continue
		var side = -1 if i==1 else 1
		var slot = 1 if i==1 else 0
		hand.scale = Vector3.ONE*.47
		var rest = .47*Vector3(side*.266,-.235+.007*sin(stride*3.49),-.46+.08*kick)
		var desired = rest
		hand.rotation.z = side*kick*.36
		if working and bolts.selected.size()>slot:
			var index = bolts.selected[slot]
			var head = bolts.heads[aim_id].get(index)
			if head:
				# Project the bolt onto the tool plane so the jaw stays seated as the wrist turns.
				var local = camera.to_local(head.global_position)
				var phase = s.turn(aim_id,index)
				var swing = sin(phase*TAU*(8 if i==2 else 4))
				hand.rotation.z = side*(.35+swing*(.13 if i==2 else .41))
				var jaw = Vector3(0,.223,-.06) if i==2 else Vector3(0,.248,0)
				var tip = hand.basis*(hand.get_child(0).transform*jaw)
				var contact = local*(.31/maxf(.1,-local.z))
				desired = contact-tip
		hand.position = hand.position.lerp(desired,1-exp(-dt*27))
	speech_time -= dt
	receipt_time -= dt
	for shell in world.shells:
		var lower = shell.has_meta("lower")
		shell.position.y = move_toward(shell.position.y,-1.84 if lower else .1,dt*1.18)
	world.shutters[1].position.y = move_toward(world.shutters[1].position.y,1.8,dt*2)
	if "door" in s.bought:
		var door = world.shutters[0]
		door.position.y = move_toward(door.position.y,5.5,dt*2)
		if door.position.y>5.4:
			menu("end")
	if s.changing():
		change_time -= dt
		if change_time<=0:
			s.advance()
			world.populate(s)
			bolts.build(world,s)
			for shell in world.shells:
				shell.position.y = -1.84
			sound.play("door")
			if abs(abs(player.position.x)-2.95)<1.6 and abs(player.position.z)<2.6:
				player.position.x = 0
			checkpoint()
	if s.signed_order and not s.witnessed and speech_time<=0:
		var point = world.figure.position+Vector3.UP*1.4
		if camera.is_position_in_frustum(point) and not trace(camera.global_position,point):
			world.figure.show()
			sight_time = .82
			s.witnessed = true
			checkpoint()
	if sight_time>0:
		sight_time -= dt
		if sight_time<=0:
			world.figure.hide()
	hud.queue_redraw()

const PAPER = Color("f7ecd2")
const GOLD = Color("ffbc35")
const DARK = Color("101e22ef")
const FADE = Color("acc2bb")
var font = ThemeDB.fallback_font

func rect(x,y,w,h,c=DARK):
	hud.draw_rect(Rect2(x,y,w,h),c)

func label(msg,x,y,size=18,col=PAPER,centre=false):
	if centre:
		x -= font.get_string_size(msg,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x/2
	hud.draw_string(font,Vector2(x,y),msg,HORIZONTAL_ALIGNMENT_LEFT,-1,size,col)

func button(msg,y,key,bright=false):
	var area = Rect2(96,y,350,49)
	var hot = area.has_point(hud.get_local_mouse_position())
	targets.append([area,key])
	hud.draw_rect(area,PAPER if hot else (GOLD if bright else Color("294044")))
	label(msg,115,y+32,19,DARK if bright or hot else PAPER)
	label("›",412,y+32,22,DARK if bright or hot else GOLD)

func draw_hud():
	targets.clear()
	if mode!="play":
		rect(0,0,1280,720,Color("09142050"))
		rect(60,63,424,594)
		rect(60,63,424,6,GOLD)
		label("01    /    RECEIVING",96,119,17,GOLD)
		label("WRECKER",93,181,54)
		label("ROOMS",93,234,54)
		var sub = {"title":"You can leave when the floor is clear.","pause":"Shift paused   /   Autosaved",
			"confirm":"Replace the saved shift?","store":"TOOL STORE     /     $%d"%s.cash,
			"end":"Fleet Service unlocked   /   $%d left"%s.cash}
		label(sub[mode],96,281,17,FADE)
		match mode:
			"title","pause":
				if saved:
					button("Continue shift" if mode=="title" else "Resume",324,"resume" if mode=="title" else "back",true)
				button("New shift",386 if saved else 324,"confirm" if saved else "new",not saved)
				button("Quit",448,"quit")
			"confirm":
				button("Start over",324,"new",true)
				button("Cancel",386,"cancel")
			"store":
				button("1    Dual spanners     "+("Owned" if "dual" in s.bought else "$30"),324,"dual",s.cash>=30)
				button("2    Trolley                 "+("Owned" if "trolley" in s.bought else "$90"),386,"trolley",s.cash>=90)
				button("3    Ratchet               "+("Owned" if "ratchet" in s.bought else "$150"),448,"ratchet",s.cash>=150)
				button("Back to floor",510,"back")
				label("Two bolts at once   /   Four slots   /   0.54 s",96,589,15,GOLD)
			"end":
				label("48 PARTS    /    4 SHELLS    /    $600",96,339,18,GOLD)
				label("End of the Receiving prototype",96,380)
				button("New shift",422,"confirm")
				button("Quit",484,"quit")
		if mode!="store":
			label("WASD    Move      /      Shift    Run",96,586,16,FADE)
		label("E    Use      Q    Drop      Tab    Manifest",96,615,16,FADE)
		return
	rect(32,28,292,78)
	rect(32,28,5,78,GOLD)
	label("RECEIVING     /     LOT  0%d"%s.lot,53,59,19)
	label("%02d left in lot    •    %02d / 48 banked"%[s.lot*24-s.bank.size(),s.bank.size()],53,87,16,FADE)
	rect(1000,28,248,78)
	label("$%d"%s.cash,1019,77,28,GOLD)
	label("LOAD   %d / %d"%[s.cargo.size(),s.capacity()],1120,60,16)
	for i in s.capacity():
		rect(1120+i*27,74,22,9,GOLD if i<s.cargo.size() else Color("536664"))
	var hint = "Hold LMB    /    Undo the bolts"
	if s.loose: hint = "E    Collect loose parts    /    R    Recover"
	if s.cargo: hint = "E    Feed hopper     /     RMB    Throw"
	if s.changing(): hint = "Next lot signed by Relief"
	elif s.bank.size()==48: hint = "Open Fleet Service    /    $200"
	elif s.cash>=150 and not s.cargo and not s.loose and "ratchet" not in s.bought: hint = "Ratchet available    /    Tool store"
	elif s.cash>=30 and not s.cargo and not s.loose and "dual" not in s.bought: hint = "Dual spanners available    /    Tool store"
	rect(32,645,412,43)
	label(hint,48,673,17,GOLD)
	var tool_name = {"single":"Spanner","dual":"Dual spanners","ratchet":"Ratchet"}[s.tool]
	rect(974,631,274,57)
	label(tool_name,990,655,17,GOLD)
	label("%.2f s    /    %s"%[s.duration(),"two bolts" if s.tool=="dual" else "bolt"],990,677,15,PAPER)
	if s.cargo:
		label(Shift.PARTS[s.cargo.back()%12]+"    $10",640,635,17,PAPER,true)
	if flash_time>0:
		var y = 306-42*(1-flash_time)
		rect(490,y-26,300,36)
		label(flash,640,y,18,GOLD,true)
	if aim_id>=0 and aim_id in bolts.heads and s.attached(aim_id):
		var centre := Vector2(640,360)
		var n = Shift.Bolts.mounts(aim_id%12).size()
		var count = n-bolts.heads[aim_id].size()
		for j in n:
			var start = -PI/2+TAU*j/n
			var end = start+TAU/n-.09
			hud.draw_arc(centre,24,start,end,24,DARK,7,true)
			hud.draw_arc(centre,24,start,end,24,GOLD if j<count else Color("eee5cc"),3,true)
		if progress>0:
			hud.draw_arc(centre,17,-PI/2,-PI/2+TAU*progress,52,GOLD,5,true)
	hud.draw_circle(Vector2(640,360),5,DARK)
	hud.draw_circle(Vector2(640,360),3,PAPER)
	if prompt:
		var w = font.get_string_size(prompt,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x+44
		rect(640-w/2,463,w,47)
		label(prompt,640,493,18,PAPER,true)

	if speech_time>0:
		rect(94,535,1092,55)
		label("RELIEF     /     "+speech,640,569,18,PAPER,true)
	if receipt_time>0:
		rect(974,122,274,200,PAPER)
		label("DEPOSIT    /    PAID",994,154,18,DARK)
		var y = 184
		for line in s.receipt.split("\n",false):
			label(line,994,y,16,DARK)
			y += 24
	if Input.is_action_pressed("manifest"):
		rect(370,108,540,492)
		label("MANIFEST     /     LOT  0%d"%s.lot,400,151,24,GOLD)
		for i in 2:
			label("BAY "+("A" if i==0 else "B"),400+255*i,189,18,FADE)
			for j in 12:
				var id = (s.lot-1)*24+12*i+j
				var state = "paid" if id in s.bank else ("load" if id in s.cargo else ("floor" if id in s.loose else "–"))
				label(Shift.PARTS[j],400+255*i,221+j*26,16)
				label(state,574+255*i,221+j*26,15,GOLD)
		label("R    Return loose parts to the marked recovery zone",400,565,16,FADE)
	if save_error:
		label("Save failed    /    Check disk space",640,125,19,GOLD,true)
