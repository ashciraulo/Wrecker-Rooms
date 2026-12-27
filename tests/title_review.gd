extends Node

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	var tree := get_tree()
	var title = load("res://scenes/title.tscn").instantiate()
	tree.root.add_child(title)
	tree.current_scene = title
	print("Save path ",OS.get_user_data_dir()," active ",not title.resume.disabled)
	await capture("new" if title.resume.disabled else "title")
	if not title.resume.disabled:
		assert(title.resume.has_focus())
		title.new_run.pressed.emit()
		await capture("confirm")
		assert(title.prompt.visible and title.prompt.get_child(1).has_focus())
		title.prompt.get_child(1).pressed.emit()
		assert(title.new_run.has_focus())
		title.resume.pressed.emit()
	else:
		assert(title.new_run.has_focus())
		title.new_run.pressed.emit()
	await tree.scene_changed
	assert(tree.current_scene is Workshop)
	print("Workshop loaded, day ",GameState.day)
	await tree.create_timer(1.2).timeout
	tree.quit()

func capture(id: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/ee_"+id+".png")
