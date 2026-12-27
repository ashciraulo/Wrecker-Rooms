class_name WorkshopProps
extends RefCounted
## Small interactables: the time clock, the shop terminal, and the quota board.


class TimeClock extends Node3D:
	var face: Label3D
	var _ready_at := -1.0

	func _ready() -> void:
		var body := Art.solid(self, Vector3(0, 0, 0.12), Vector3(0.4, 0.55, 0.24), Art.paint(Color(0.62, 0.56, 0.42), "painted_metal", 5.0))
		body.set_meta(&"interact_target", self)
		Art.box(self, Vector3(0, 0.1, 0.245), Vector3(0.3, 0.16, 0.01), Greybox.mat(Color(0.05, 0.04, 0.03), 0.0, false))
		Art.box(self, Vector3(0, 0.3, 0.14), Vector3(0.44, 0.05, 0.28), Art.paint(Color(0.3, 0.27, 0.2), "painted_metal", 5.0))
		Art.box(self, Vector3(0, -0.2, 0.25), Vector3(0.12, 0.02, 0.01), Greybox.mat(Color(0.02, 0.02, 0.02), 0.0, false))  # card slot
		face = Greybox.label(self, "7:58", Vector3(0, 0.1, 0.252), 0.006, Color(1.0, 0.4, 0.25), 32, 0.27)
		Greybox.label(self, "TIME CLOCK", Vector3(0, -0.12, 0.242), 0.004, Color(0.1, 0.1, 0.1), 24, 0.36)
		Greybox.box_mesh(self, Vector3(0.14, -0.2, 0.25), Vector3(0.06, 0.06, 0.03), Color(0.7, 0.15, 0.1))

	func _process(_delta: float) -> void:
		if GameState.shift_active:
			var t := GameState.shift_time_left
			face.text = "%d:%02d" % [int(t) / 60, int(t) % 60] if t > 0.0 else "OUT"
		else:
			face.text = "IN"

	func get_prompt(_player) -> String:
		if GameState.all_quotas_done():
			return "Shift complete"
		if GameState.play_time < _ready_at:
			return "Stamping card..."
		if not GameState.shift_active:
			return "[E] Clock in  (start day %d)" % GameState.day
		if GameState.is_time_up():
			return "[E] Clock out"
		return "[Hold E] Clock out early"

	## Clocking out early needs a hold, so you can't end a shift by accident.
	func get_hold_time() -> float:
		return 1.0 if GameState.shift_active and not GameState.is_time_up() else 0.0

	func interact(_player) -> void:
		if GameState.all_quotas_done() or GameState.play_time < _ready_at:
			return
		_ready_at = GameState.play_time + 0.85
		Sfx.play_3d(&"clock_punch", global_position, -2.0, 1.0, 0.03)
		if GameState.shift_active:
			var summary := GameState.clock_out()
			Greybox.float_text(get_parent(), "Day %d done" % summary.get("day", 0), global_position + Vector3(0, 0.5, 0.3), Color(0.7, 1.0, 0.7))
		else:
			GameState.start_shift()
			Greybox.float_text(get_parent(), "Day %d" % GameState.day, global_position + Vector3(0, 0.5, 0.3), Color(1.0, 0.85, 0.4))


class ShopTerminal extends Node3D:
	signal opened

	func _ready() -> void:
		var beige := Art.paint(Color(0.78, 0.72, 0.6), "painted_metal", 6.0)
		var body := Art.solid(self, Vector3(0, 0.25, 0), Vector3(0.5, 0.45, 0.45), beige)
		body.set_meta(&"interact_target", self)
		Art.box(self, Vector3(0, 0.25, -0.3), Vector3(0.36, 0.34, 0.2), beige)  # CRT back
		Art.box(self, Vector3(0, 0.27, 0.226), Vector3(0.38, 0.3, 0.01), Greybox.mat(Color(0.25, 0.9, 0.45), 1.5))
		Greybox.label(self, "CATALOGUE", Vector3(0, 0.27, 0.233), 0.0035, Color(0.02, 0.15, 0.05), 32, 0.32)
		Art.box(self, Vector3(0, 0.02, 0.35), Vector3(0.45, 0.04, 0.18), beige)
		for i in 3:
			Art.box(self, Vector3(0, 0.045, 0.3 + i * 0.045), Vector3(0.4, 0.01, 0.03), Greybox.mat(Color(0.35, 0.33, 0.3)))

	func get_prompt(_player) -> String:
		if GameState.shift_active:
			return "Parts counter  (clock out first)"
		return "[E] Parts counter"

	func interact(_player) -> void:
		if GameState.shift_active:
			Sfx.play_2d(&"deny", -10.0)
			return
		Sfx.play_3d(&"terminal_beep", global_position, -8.0, 1.0, 0.0)
		opened.emit()


class QuotaBoard extends Node3D:
	## One Label3D per line: multi-line Label3Ds drew stray glyphs in the Compatibility renderer.
	var rows: Array[Label3D] = []
	var header: Label3D

	func _ready() -> void:
		var body := Art.solid(self, Vector3(0, 0, 0.03), Vector3(2.4, 1.5, 0.06), Art.surface("chalkboard"))
		body.set_meta(&"interact_target", self)
		var frame := Art.surface("wood")
		Art.box(self, Vector3(0, 0.82, 0.03), Vector3(2.5, 0.14, 0.08), frame)
		Art.box(self, Vector3(0, -0.78, 0.05), Vector3(2.5, 0.06, 0.1), frame)
		for sx in [-1.0, 1.0]:
			Art.box(self, Vector3(sx * 1.22, 0, 0.04), Vector3(0.06, 1.6, 0.08), frame)
		Art.box(self, Vector3(0.6, -0.72, 0.08), Vector3(0.12, 0.03, 0.03), Greybox.mat(Color(0.9, 0.9, 0.85)))  # chalk
		header = Greybox.label(self, "GOALS", Vector3(0, 0.5, 0.065), 0.008, Color(1.0, 0.85, 0.4), 48, 2.1)
		for i in 5:
			var l := Greybox.label(self, "", Vector3(-1.05, 0.18 - i * 0.2, 0.065), 0.0045, Color(0.9, 0.92, 0.85), 40, 2.1)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			rows.append(l)
		GameState.quotas_changed.connect(refresh)
		GameState.stats_changed.connect(refresh)
		refresh()

	func refresh() -> void:
		var q := GameState.current_quota()
		var lines := PackedStringArray()
		if q.is_empty():
			header.text = "TARGET MET"
			lines = PackedStringArray(["The middle shutter is open."])
		else:
			header.text = q.title
			for t in q.tasks:
				var mark := "[x]" if GameState.is_task_done(t) else "[  ]"
				var prog := ""
				var target := GameState.task_target(t)
				if target >= 1000:
					prog = "   %d%%" % floori(100.0 * GameState.task_progress(t) / target)
				elif target > 1:
					prog = "   %d/%d" % [GameState.task_progress(t), target]
				lines.append("%s  %s%s" % [mark, GameState.task_label(t), prog])
		for i in rows.size():
			rows[i].text = lines[i] if i < lines.size() else ""

	func get_prompt(_player) -> String:
		return "Quota board"

	func interact(_player) -> void:
		pass
