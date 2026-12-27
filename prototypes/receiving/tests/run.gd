extends SceneTree

const Shift = preload("res://shift.gd")
const PATH = "user://receiving-test.json"
var failures := 0
var checks := 0

func check(ok, message):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", message)

func strip(s,id):
	for index in Shift.Bolts.mounts(id%12).size():
		if not s.wind(id,index,s.duration()):
			return false
	return id in s.loose

func route(upgrades):
	var s = Shift.new()
	check(not s.purchase("dual") and not s.purchase("trolley") and not s.purchase("door"),"insufficient funds")
	check(not strip(s,10) and not strip(s,11),"bonnet")
	check(not strip(s,24),"future lot")
	check(not s.wind(0,0,.65),"short work")
	for car in [1,0,2,3]:
		for idx in 12:
			var id = car*12+idx
			if idx==10:
				check(not strip(s,id+1),"battery prerequisite")
			check(strip(s,id),"strip %s"%id)
			check(not strip(s,id),"duplicate strip")
			if s.cargo.size()==s.capacity():
				check(not s.collect(id),"full load")
				var pay = s.deposit()
				check(pay==10*s.capacity(),"payout")
				check(s.deposit()==0,"empty deposit")
			if id==13:
				check(s.save(PATH),"mid-car save")
				s = Shift.restore(PATH)
				check(s and s.cargo==[12] and s.loose==[13],"reload loose and cargo")
				check(is_equal_approx(s.turn(0,0),.65/1.45),"partial bolt saved")
				check(s.drop()==12 and s.collect(12),"drop and recover")
			check(s.collect(id) and not s.collect(id),"claim once")
			if id==14 and upgrades:
				check(s.deposit()==30,"first payout")
				check(s.purchase("dual") and s.tool=="dual","dual spanners")
				check(not s.purchase("dual"),"repeat purchase")
		check(s.deposit()==s.capacity()*10+30,"shell")
		check(s.deposit()==0,"no duplicate bonus")
		if car==1 and upgrades:
			check(s.purchase("trolley") and s.capacity()==4,"trolley")
		if car==0:
			check(s.changing() and not s.purchase("door"),"signed order")
			check(s.save(PATH),"save change")
			s = Shift.restore(PATH)
			check(s.changing() and s.bank.size()==24,"reload change")
			s.advance()
			s.advance()
			s.witnessed = true
			check(s.lot==2 and not s.changing(),"one change")
	check(s.purchase("door") and not s.purchase("door"),"door")
	check(s.cash==(280 if upgrades else 400),"balance")
	check(s.save(PATH) and s.save(PATH),"rotate")
	var f = FileAccess.open(PATH,FileAccess.WRITE)
	f.store_string("{")
	f.close()
	var recovered = Shift.restore(PATH)
	check(recovered and recovered.bank==s.bank and recovered.bought==s.bought and recovered.cash==s.cash and recovered.witnessed,"backup")

func test_bolts():
	var s = Shift.new()
	var count = 0
	for part in 12:
		count += Shift.Bolts.mounts(part).size()
	check(count==42,"42 fasteners per hatch")
	check(s.wind(0,2,s.duration()),"wind rear lug")
	check(not s.wind(0,2,s.duration()),"removed lug cannot repeat")
	check(not s.wind(0,1,.4),"incomplete turn")
	check(s.save(PATH),"save working wheel")
	var restored = Shift.restore(PATH)
	check(restored and restored.turn(0,2)==1 and restored.turn(0,1)>0,"restore individual lugs")
	check(restored.wind(0,1,1.06) and restored.wind(0,0,1.45) and restored.wind(0,3,1.45),"finish partial wheel")
	check(restored.turns.is_empty() and restored.loose==[0],"retire progress after release")
	restored.save(PATH)
	var old = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	old.version = 1
	old.erase("turns")
	old.erase("tool")
	var f = FileAccess.open(PATH,FileAccess.WRITE)
	f.store_string(JSON.stringify(old))
	f.close()
	restored = Shift.restore(PATH)
	check(restored and restored.loose==[0] and restored.tool=="single","v1 migration")

func _initialize():
	call_deferred("run")

func run():
	test_bolts()
	route(false)
	route(true)
	var game = load("res://main.tscn").instantiate()
	game.save_path = PATH
	root.add_child(game)
	game.start()
	await physics_frame
	await physics_frame
	check(game.sound.cues.size()==13,"audio cues")
	Input.action_press("forward")
	for i in 12:
		await physics_frame
	Input.action_release("forward")
	check(game.player.position.z<5.4,"walk")
	game.menu("pause")
	var pos = game.player.position
	await physics_frame
	check(game.player.position==pos,"pause")
	game.menu("play")
	for bay in 2:
		var x = -2.95+bay*5.9
		for idx in 12:
			var id = bay*12+idx
			var target = game.world.parts[id]
			var p = target.global_position
			var eye = Vector3(p.x,1.6,2.87 if p.z>0 else -2.87)
			if idx<6:
				eye = Vector3(x+sign(p.x-x)*2.05,1.6,p.z)
			if idx==0:
				check(game.trace(Vector3(x-1.3,1.6,p.z),p)!=target,"car occlusion")
			if idx==6:
				check(game.trace(eye,game.world.parts[bay*12+10].global_position)==target,"bonnet blocks battery")
			game.player.position = eye-Vector3.UP*1.6
			game.camera.look_at(p)
			await physics_frame
			check(game.trace(eye,p)==target,"reach %s"%id)
			Input.action_press("strip")
			if id==0:
				for frame in 42:
					await physics_frame
				Input.action_release("strip")
				await physics_frame
				var partial = game.progress
				check(partial>.4 and partial<.6,"partial wind")
				await physics_frame
				check(game.progress==partial,"release keeps work")
				Input.action_press("strip")
				for frame in 49:
					await physics_frame
				check(game.s.attached(id) and game.bolts.heads[id].size()==3,"one bolt removed")
			if id==3:
				game.action("dual")
				check(game.s.tool=="dual","equip dual")
			for turn in 8:
				if not game.s.attached(id):
					break
				game.interact(game.s.duration())
				if id==3 and turn==0:
					check(game.bolts.heads[id].size()==2,"two bolts per stroke")
			Input.action_release("strip")
			await physics_frame
			check(id in game.s.loose,"hold to strip %s"%id)
			if id not in game.s.loose:
				continue
			var loose = game.world.parts[id]
			check(loose is RigidBody3D,"pickup physics")
			if idx==0:
				for j in 75:
					await physics_frame
				check(loose.position.y>0 and loose.position.y<.5,"lands on floor")
				loose.position.y = -1
				await physics_frame
				check(loose.position.y>=0,"out of bounds recovery")
			game.player.position = Vector3(loose.position.x,0,loose.position.z+.48)
			game.camera.look_at(loose.position)
			game.use_requested = true
			await physics_frame
			check(id in game.s.cargo,"E collect %s"%id)
			if game.s.cargo.size()==3:
				game.player.position = Vector3(0,0,-4.2)
				game.camera.look_at(Vector3(0,.8,-5.95))
				game.use_requested = true
				await physics_frame
				check(game.s.cargo.is_empty(),"E deposit")
	check(game.s.changing(),"gameplay transition")
	check(game.world.shells[0].has_meta("lower") and game.world.shells[1].has_meta("lower"),"clear both lifts")
	game.change_time = .01
	await physics_frame
	check(game.s.lot==2 and game.world.parts.has(47),"second lot spawned")
	check(game.world.shells[0].position.y<0,"lot rises from floor")
	game.player.position = Vector3(-1.65,0,-4.4)
	game.camera.look_at(game.world.figure.position+Vector3.UP*1.4)
	game.speech_time = 0
	await physics_frame
	check(game.s.witnessed and game.world.figure.visible,"sighting in view")
	game.sight_time = .001
	await physics_frame
	check(not game.world.figure.visible,"retire sighting")
	for id in range(24,48):
		strip(game.s,id)
		game.s.collect(id)
		if game.s.cargo.size()==3:
			game.s.deposit()
	game.action("ratchet")
	check(game.s.tool=="ratchet" and game.s.duration()==.54,"ratchet bought")
	game.player.position = Vector3(0,0,-7)
	game.camera.look_at(Vector3(0,1,-9))
	game.use_requested = true
	await physics_frame
	check(game.s.cash==220 and "door" in game.s.bought,"release door")
	await create_timer(2.1).timeout
	check(game.mode=="end","end at threshold")
	game.start()
	await physics_frame
	check(game.s.cash==0 and not game.s.witnessed and game.s.bank.is_empty(),"reset shift")
	for id in [0,1]:
		strip(game.s,id)
		game.s.collect(id)
	game.world.populate(game.s)
	game.bolts.build(game.world,game.s)
	game.show_load()
	game.player.position = Vector3(0,.01,-2.65)
	game.camera.look_at(Vector3(0,1.67,-5.95))
	game.toss_requested = 2
	for frame in 52:
		await physics_frame
	check(game.s.bank==[1] and game.s.cargo==[0] and game.s.cash==10,"throw lands and banks only thrown part")
	check(game.s.deposit(1)==0,"no double pay on throw")
	await create_timer(1.8).timeout
	print("%d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
