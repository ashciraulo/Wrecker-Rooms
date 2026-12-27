extends Node
func _ready():
	run.call_deferred()
func run():
	GameState.autosave_enabled=false
	Prop.muted=true
	var ws=Workshop.new()
	ws.use_save=false
	add_child(ws)
	ws.hud.hide()
	ws.player.tool_view.hide()
	var stage:=8
	for a in OS.get_cmdline_user_args():
		if a.begins_with("stage="): stage=int(a.trim_prefix("stage="))
	if stage>0:
		GameState.quota_index=stage*2-1
		ws.get_node("Takeover")._advance(-1)
	ws.get_node("Takeover")._set_style(stage/8.)
	var beast=OvertimeFigure.new()
	ws.add_child(beast)
	beast.appear(Vector3(0,0,1),Vector3(0,0,5))
	print("bones ",beast.rig.get_bone_count())
	for m in beast.find_children("*","MeshInstance3D",true,false):
		print(m.name," ",m.mesh.surface_get_material(0).resource_name)
	var camera=Camera3D.new()
	ws.add_child(camera)
	camera.make_current()
	camera.fov=52
	await get_tree().create_timer(.8).timeout
	for id in ["eyes","face","body","side","back"]:
		camera.position=Vector3(0,2.03,2.55) if id=="face" else Vector3(0,1.44,3.79)
		if id=="eyes":
			camera.position=Vector3(.25,2.05,2.05)
		camera.look_at(Vector3(0,1.96 if id in ["face","eyes"] else 1.22,1))
		if id=="side":
			beast.rotation.y+=1.1
		if id=="back":
			beast.rotation.y=0
		for i in 3:
			if id=="side": beast.stride(.1)
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://build/gullet_"+str(stage)+id+".png")
	get_tree().quit()
