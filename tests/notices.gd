extends SceneTree

func _initialize():
	var file = FileAccess.open("res://build/windows/Godot-Notices.txt",FileAccess.WRITE)
	file.store_line(Engine.get_license_text())
	for item in Engine.get_copyright_info():
		file.store_line("\n"+item.name)
		for part in item.parts:
			for notice in part.copyright:
				file.store_line(notice)
			file.store_line(part.license)
	var licences = Engine.get_license_info()
	for name in licences:
		file.store_line("\n"+name+"\n"+licences[name])
	file.close()
	quit()
