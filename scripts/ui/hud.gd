class_name Hud
extends CanvasLayer
## On-screen UI: crosshair, prompts, cash, tool, Prop's subtitles, quotas, shop and pause menu.

signal new_game_requested
signal shop_closed

const AMBER := Color(1.0, 0.82, 0.4)
const PAPER := Color(0.92, 0.9, 0.82)

var player: Player
var ring: ProgressRing
var prompt: Label
var cash_label: Label
var tool_label: Label
var hands_label: Label
var subtitle: Label
var subtitle_panel: PanelContainer
var quota_label: Label
var help_label: Label
var shop: PanelContainer
var shop_list: VBoxContainer
var shop_cash: Label
var shop_scroll: ScrollContainer
var shop_tab_buttons := {}
## Open catalogue tab (Catalogue.TABS) and whether maxed items are listed.
var shop_tab: StringName = &"items"
var shop_show_owned := false
var pause: PanelContainer
var shift_label: Label
var powerup_label: Label
var summary_panel: PanelContainer
var summary_label: Label
var _summary_time := 0.0
var _blink := 0.0

var _shown_cash := 0.0
var _sub_full := ""
var _sub_time := 0.0
var _sub_duration := 0.0


func _ready() -> void:
	layer = 2
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.theme = _make_theme()

	ring = ProgressRing.new()
	_place(ring, Vector2(0.5, 0.5), Rect2(-16, -16, 32, 32))
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(ring)

	prompt = _label(root, "", 13, PAPER)
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(prompt, Vector2(0.5, 0.5), Rect2(-300, 22, 600, 20))

	cash_label = _label(root, "$0", 22, AMBER)
	_place(cash_label, Vector2(0, 0), Rect2(14, 8, 200, 30))

	quota_label = _label(root, "", 11, PAPER)
	quota_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_place(quota_label, Vector2(1, 0), Rect2(-274, 10, 260, 100))

	tool_label = _label(root, "", 12, PAPER)
	tool_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_place(tool_label, Vector2(1, 1), Rect2(-314, -46, 300, 36))

	hands_label = _label(root, "", 11, Color(0.8, 0.8, 0.75))
	_place(hands_label, Vector2(0, 1), Rect2(14, -44, 400, 18))

	help_label = _label(root, "WASD move  Shift run  LMB unbolt  E use  Q drop  RMB throw  1-6 tools  Esc menu  F11 fullscreen  H hide", 9, Color(0.75, 0.75, 0.7, 0.8))
	_place(help_label, Vector2(0, 1), Rect2(14, -22, 600, 14))

	subtitle_panel = PanelContainer.new()
	_place(subtitle_panel, Vector2(0.5, 1), Rect2(-280, -120, 560, 40))
	subtitle_panel.visible = false
	root.add_child(subtitle_panel)
	subtitle = _label(subtitle_panel, "", 13, PAPER)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	shift_label = _label(root, "", 14, AMBER)
	shift_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(shift_label, Vector2(0.5, 0), Rect2(-200, 8, 400, 20))
	powerup_label = _label(root, "", 11, Color(0.75, 0.9, 0.8))
	_place(powerup_label, Vector2(0, 1), Rect2(14, -92, 400, 46))
	powerup_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	summary_panel = PanelContainer.new()
	_place(summary_panel, Vector2(0.5, 0.5), Rect2(-160, -120, 320, 100))
	summary_panel.visible = false
	summary_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(summary_panel)
	summary_label = _label(summary_panel, "", 13, PAPER)
	summary_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	GameState.clocked_out.connect(_on_clocked_out)
	GameState.shift_started.connect(func(_d): summary_panel.visible = false)
	GameState.shift_failed.connect(_on_shift_failed)

	_build_shop(root)
	_build_pause(root)

	GameState.cash_changed.connect(func(_c, d): if d > 0: Sfx.play_2d(&"cash_tick", -16.0))
	GameState.tool_equipped.connect(func(_t): _refresh_tool())
	GameState.quotas_changed.connect(_refresh_quota)
	GameState.stats_changed.connect(_refresh_quota)
	Prop.line_started.connect(_on_prop_line)
	Prop.queue_finished.connect(func(): subtitle_panel.visible = false)
	_shown_cash = GameState.cash
	_refresh_tool()
	_refresh_quota()


func _exit_tree() -> void:
	if shop != null and shop.visible:
		Prop.hold(false)


func bind_player(p: Player) -> void:
	player = p
	p.target_changed.connect(func(t): prompt.text = t)
	p.work_progress.connect(ring.set_progress)
	p.hands_changed.connect(_refresh_hands)
	_refresh_hands()


## Pins a control to an anchor point (0..1 of the screen) with offsets in pixels.
func _place(c: Control, anchor: Vector2, r: Rect2) -> void:
	c.anchor_left = anchor.x
	c.anchor_right = anchor.x
	c.anchor_top = anchor.y
	c.anchor_bottom = anchor.y
	c.offset_left = r.position.x
	c.offset_top = r.position.y
	c.offset_right = r.position.x + r.size.x
	c.offset_bottom = r.position.y + r.size.y


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 13
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.04, 0.04, 0.035, 0.82)
	panel.border_color = Color(0.45, 0.4, 0.3)
	panel.set_border_width_all(1)
	panel.set_content_margin_all(8)
	t.set_stylebox("panel", "PanelContainer", panel)
	var btn := StyleBoxFlat.new()
	btn.bg_color = Color(0.2, 0.18, 0.14)
	btn.set_content_margin_all(4)
	var btn_hover := btn.duplicate()
	btn_hover.bg_color = Color(0.45, 0.35, 0.15)
	var btn_dis := btn.duplicate()
	btn_dis.bg_color = Color(0.1, 0.1, 0.09)
	t.set_stylebox("normal", "Button", btn)
	t.set_stylebox("hover", "Button", btn_hover)
	t.set_stylebox("pressed", "Button", btn_hover)
	t.set_stylebox("disabled", "Button", btn_dis)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", PAPER)
	t.set_color("font_disabled_color", "Button", Color(0.45, 0.45, 0.4))
	return t


func _label(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _update_shift(delta: float) -> void:
	_blink += delta
	if GameState.shift_active:
		if GameState.is_time_up():
			var o := int(GameState.overtime)
			shift_label.text = "DAY %d   CLOCK OUT  +%d:%02d" % [GameState.day, o / 60, o % 60]
			shift_label.modulate = Color(1, 0.3, 0.25) if fmod(_blink, 1.0) < 0.6 else Color(1, 0.8, 0.7)
		else:
			var t := int(ceilf(GameState.shift_time_left))
			shift_label.text = "DAY %d   %d:%02d" % [GameState.day, t / 60, t % 60]
			shift_label.modulate = Color.WHITE if GameState.shift_time_left > 30.0 else Color(1, 0.6, 0.4)
	else:
		shift_label.text = "DAY %d   OFF THE CLOCK" % GameState.day
		shift_label.modulate = Color(0.8, 0.8, 0.75)
	var lines := PackedStringArray()
	for pw in GameState.powerups:
		if not GameState.owns(pw.id):
			continue
		var state := "ready"
		if GameState.powerup_time.has(pw.id):
			state = "%ds" % int(ceilf(GameState.powerup_time[pw.id]))
		elif GameState.powerups_used.has(pw.id):
			state = "used this shift"
		elif not GameState.shift_active:
			state = "ready next shift"
		lines.append("[%s] %s: %s" % [pw.key_label, pw.display_name, state])
	powerup_label.text = "\n".join(lines)
	if summary_panel.visible:
		_summary_time -= delta
		if _summary_time <= 0.0:
			summary_panel.visible = false


func _on_clocked_out(day: int, summary: Dictionary) -> void:
	var lines := PackedStringArray(["DAY %d DONE" % day,
		"Earned $%d   Parts in the Chute: %d" % [summary.earned, summary.delivered]])
	if summary.overtime > 0.5:
		var o := int(summary.overtime)
		lines.append("Overtime %d:%02d (unpaid)" % [o / 60, o % 60])
	lines.append("The catalogue is open. Clock in when you're ready.")
	summary_label.text = "\n".join(lines)
	summary_panel.visible = true
	_summary_time = 8.0


func _on_shift_failed(day: int, reason: String) -> void:
	summary_label.text = "DAY %d LOST\n%s" % [day, reason]
	summary_panel.visible = true
	_summary_time = 999.0


func _process(delta: float) -> void:
	_update_shift(delta)
	# Cash counts up rather than jumping.
	if absf(_shown_cash - GameState.cash) > 0.5:
		_shown_cash = lerpf(_shown_cash, GameState.cash, minf(delta * 8.0, 1.0))
	else:
		_shown_cash = GameState.cash
	cash_label.text = "$%d" % roundi(_shown_cash)
	if subtitle_panel.visible and _sub_full != "":
		_sub_time += delta
		var chars := mini(int(_sub_time * 45.0), _sub_full.length())
		subtitle.text = "PROP:  " + _sub_full.substr(0, chars)
	if shop.visible:
		_refresh_shop_buttons()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		if shop.visible:
			close_shop()
		else:
			toggle_pause()
		get_viewport().set_input_as_handled()
	elif shop.visible and event.is_action_pressed(&"interact"):
		close_shop()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_H:
		help_label.visible = not help_label.visible
		quota_label.visible = help_label.visible
	elif event is InputEventMouseButton and event.pressed and not shop.visible and not pause.visible:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_prop_line(text: String, duration: float) -> void:
	_sub_full = text
	_sub_time = 0.0
	_sub_duration = duration
	subtitle_panel.visible = true


func _refresh_tool() -> void:
	var t := GameState.get_tool()
	var extra := ""
	if t.bolts_at_once > 1:
		extra = ", %d bolts at once" % t.bolts_at_once
	tool_label.text = "%s\n%.1fs per bolt%s" % [t.display_name, GameState.bolt_time(t), extra]


func _refresh_hands() -> void:
	if player == null or player.held.is_empty():
		hands_label.text = ""
		return
	var names := PackedStringArray()
	for p in player.held:
		names.append(p.def.display_name)
	hands_label.text = "Carrying: " + ", ".join(names)


func _refresh_quota() -> void:
	var q := GameState.current_quota()
	if q.is_empty():
		quota_label.text = "TARGET MET\nKeep working."
		return
	var lines := PackedStringArray([q.title])
	for t in q.tasks:
		var mark := "x" if GameState.is_task_done(t) else " "
		var prog := ""
		var target := GameState.task_target(t)
		if target > 1:
			prog = " %d/%d" % [GameState.task_progress(t), target]
		lines.append("%s%s [%s]" % [GameState.task_label(t), prog, mark])
	quota_label.text = "\n".join(lines)


# --- Shop -----------------------------------------------------------------------

func _build_shop(root: Control) -> void:
	shop = PanelContainer.new()
	_place(shop, Vector2(0.5, 0.5), Rect2(-260, -225, 520, 450))
	shop.visible = false
	root.add_child(shop)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	shop.add_child(v)
	var title := _label(v, "PARTS & TOOLS CATALOGUE", 16, AMBER)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	shop_cash = _label(v, "", 12, PAPER)
	shop_cash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Two tabs: things to buy, and upgrades to things you have.
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	v.add_child(tabs)
	var group := ButtonGroup.new()
	for tab in Catalogue.TABS:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = Vector2(0, 26)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.button_pressed = tab == shop_tab
		b.pressed.connect(func(): show_shop_tab(tab))
		tabs.add_child(b)
		shop_tab_buttons[tab] = b
	# Each tab scrolls once it outgrows the panel.
	shop_scroll = ScrollContainer.new()
	shop_scroll.custom_minimum_size = Vector2(0, 290)
	shop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(shop_scroll)
	shop_list = VBoxContainer.new()
	shop_list.add_theme_constant_override("separation", 6)
	shop_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shop_scroll.add_child(shop_list)
	var bottom := HBoxContainer.new()
	v.add_child(bottom)
	var owned := CheckButton.new()
	owned.text = "Show owned"
	owned.add_theme_font_size_override("font_size", 11)
	owned.add_theme_color_override("font_color", PAPER)
	owned.add_theme_color_override("font_hover_color", AMBER)
	owned.add_theme_color_override("font_pressed_color", PAPER)
	owned.button_pressed = shop_show_owned
	owned.toggled.connect(func(on):
		shop_show_owned = on
		_rebuild_shop())
	bottom.add_child(owned)
	var close := Button.new()
	close.text = "Close  [E]"
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.pressed.connect(close_shop)
	bottom.add_child(close)


func show_shop_tab(tab: StringName) -> void:
	shop_tab = tab
	for t in shop_tab_buttons:
		shop_tab_buttons[t].set_pressed_no_signal(t == tab)
	_rebuild_shop()
	shop_scroll.scroll_vertical = 0


## Rebuilds the open tab's rows under their group headings; items appear as quotas unlock them.
func _rebuild_shop() -> void:
	for row in shop_list.get_children():
		shop_list.remove_child(row)
		row.queue_free()
	var groups := Catalogue.grouped(GameState.shop_items(), shop_tab, shop_show_owned)
	if groups.is_empty():
		var none := _label(shop_list, "Nothing here yet. Prop will let you know.", 11, Color(0.7, 0.7, 0.65))
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for g in groups:
		if g != groups[0]:
			var gap := Control.new()
			gap.custom_minimum_size = Vector2(0, 4)
			shop_list.add_child(gap)
		var head := _label(shop_list, String(g[0]).to_upper(), 11, AMBER)
		head.set_meta(&"heading", true)
		var rule := ColorRect.new()
		rule.color = Color(0.45, 0.4, 0.3, 0.7)
		rule.custom_minimum_size = Vector2(0, 1)
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shop_list.add_child(rule)
		for item in g[1]:
			shop_list.add_child(_shop_row(item))
	_refresh_shop_buttons()


func _shop_row(item: Resource) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.set_meta(&"item", item.id)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var title := _label(info, item.display_name, 13, PAPER)
	title.set_meta(&"base", item.display_name)
	var d := _label(info, item.description, 10, Color(0.7, 0.7, 0.65))
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(330, 0)
	var b := Button.new()
	b.custom_minimum_size = Vector2(84, 28)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.set_meta(&"item", item.id)
	var id: StringName = item.id
	b.pressed.connect(func():
		if GameState.buy(id):
			Sfx.play_2d(&"purchase", -4.0)
			var keep := shop_scroll.scroll_vertical
			_rebuild_shop()
			shop_scroll.set_deferred(&"scroll_vertical", keep)
		else:
			Sfx.play_2d(&"deny", -8.0))
	row.add_child(b)
	return row


## Rows of the open tab ([HBoxContainer] with meta &"item"), for tests and refreshes.
func shop_rows() -> Array:
	return shop_list.get_children().filter(func(c): return c.has_meta(&"item") and not c.is_queued_for_deletion())


func _refresh_shop_buttons() -> void:
	shop_cash.text = "You have $%d" % GameState.cash
	var items := GameState.shop_items()
	for tab in Catalogue.TABS:
		var n := Catalogue.affordable(items, tab)
		shop_tab_buttons[tab].text = Catalogue.TAB_TITLES[tab] + ("  (%d)" % n if n > 0 else "")
	for row in shop_rows():
		var b: Button = row.get_child(1)
		var id: StringName = b.get_meta(&"item")
		var title: Label = row.get_child(0).get_child(0)
		var max_lv := GameState.max_level(id)
		if max_lv > 1:
			title.text = "%s  (%d/%d)" % [title.get_meta(&"base"), GameState.level(id), max_lv]
		row.modulate.a = 0.55 if GameState.is_maxed(id) else 1.0
		if GameState.is_maxed(id):
			b.text = "Owned" if max_lv == 1 else "Maxed"
			b.disabled = true
		else:
			b.text = "$%s" % GameState._thousands(GameState.price_of(id))
			b.disabled = GameState.cash < GameState.price_of(id)


func open_shop() -> void:
	shop.visible = true
	summary_panel.visible = false
	# Prop holds his lines while the catalogue covers the subtitles.
	Prop.hold(true)
	subtitle_panel.visible = false
	_rebuild_shop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	prompt.visible = false
	if player:
		player.input_enabled = false


func close_shop() -> void:
	shop.visible = false
	prompt.visible = true
	Prop.hold(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if player:
		player.input_enabled = true
	shop_closed.emit()


# --- Pause --------------------------------------------------------------------------

func _build_pause(root: Control) -> void:
	pause = PanelContainer.new()
	_place(pause, Vector2(0.5, 0.5), Rect2(-140, -220, 280, 440))
	pause.visible = false
	pause.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(pause)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	pause.add_child(v)
	var t := _label(v, "PAUSED", 16, AMBER)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sens_label := _label(v, "Mouse sensitivity", 11, PAPER)
	sens_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sens := HSlider.new()
	sens.min_value = 0.0005
	sens.max_value = 0.006
	sens.step = 0.0001
	sens.value = 0.0025
	sens.value_changed.connect(func(x): if player: player.mouse_sensitivity = x)
	v.add_child(sens)
	var fullscreen := CheckButton.new()
	fullscreen.text = "Fullscreen  (F11)"
	fullscreen.button_pressed = GameState.is_fullscreen() or DisplayServer.get_name() == "headless"
	fullscreen.toggled.connect(GameState.set_fullscreen)
	v.add_child(fullscreen)
	pause.visibility_changed.connect(func(): fullscreen.set_pressed_no_signal(GameState.is_fullscreen()))
	var wobble := CheckButton.new()
	wobble.text = "Retro vertex wobble"
	wobble.button_pressed = Art.wobble_enabled()
	wobble.toggled.connect(Art.set_wobble)
	v.add_child(wobble)
	v.add_child(AudioSettings.new())
	# The game saves at clock-in and clock-out. Quitting mid-shift loses that shift.
	for entry in [["Resume", toggle_pause],
			["New game (wipes save)", func(): toggle_pause(); new_game_requested.emit()],
			["Quit  (a shift in progress is lost)", func():
				if not GameState.shift_active:
					GameState.save_game()
				get_tree().quit()]]:
		var b := Button.new()
		b.text = entry[0]
		b.custom_minimum_size = Vector2(0, 26)
		b.pressed.connect(entry[1])
		v.add_child(b)


func toggle_pause() -> void:
	pause.visible = not pause.visible
	get_tree().paused = pause.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if pause.visible else Input.MOUSE_MODE_CAPTURED
