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
var hands_label: Label
var subtitle_panel: Label
var quota_label: Label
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
var boosts: Control
var controls: VBoxContainer
var settings: VBoxContainer
var summary_panel: PanelContainer
var summary_day: Label
var summary_rows: VBoxContainer
var _summary := {}
var _blink := 0.0

var _shown_cash := 0.0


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
	_place(quota_label, Vector2(1, 0), Rect2(-294, 10, 280, 198))
	quota_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quota_label.add_theme_constant_override("line_spacing", 1)

	hands_label = _label(root, "", 11, Color(0.8, 0.8, 0.75))
	_place(hands_label, Vector2(0, 1), Rect2(14, -70, 400, 18))

	subtitle_panel = preload("res://scripts/ui/pa_caption.gd").new()
	root.add_child(subtitle_panel)

	shift_label = _label(root, "", 14, AMBER)
	shift_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(shift_label, Vector2(0.5, 0), Rect2(-200, 8, 400, 20))
	boosts = preload("res://scripts/ui/boost_icons.gd").new()
	boosts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(boosts)
	_place(boosts, Vector2(0,1), Rect2(12,-49,80,36))
	GameState.clocked_out.connect(_on_clocked_out)
	GameState.shift_started.connect(func(_d): close_summary())

	_build_summary(root)
	_build_shop(root)
	_build_pause(root)
	GameState.cash_changed.connect(func(_c, d): if d > 0: Sfx.play_2d(&"cash_tick", -16.0))
	GameState.quotas_changed.connect(_refresh_quota)
	GameState.stats_changed.connect(_refresh_quota)
	Prop.line_started.connect(_on_prop_line)
	Prop.queue_finished.connect(func(): subtitle_panel.visible = false)
	_shown_cash = GameState.cash
	_refresh_quota()


func _exit_tree() -> void:
	if (shop != null and shop.visible) or (summary_panel != null and summary_panel.visible):
		Prop.shopping = false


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
	boosts.queue_redraw()


# --- End-of-shift summary ---------------------------------------------------------

func _build_summary(root: Control) -> void:
	summary_panel = PanelContainer.new()
	PanelKit.mount(summary_panel, preload("res://assets/ui/summary.png"))
	_place(summary_panel, Vector2(0.5, 0.5), Rect2(-180, -165, 360, 270))
	summary_panel.visible = false
	root.add_child(summary_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	summary_panel.add_child(v)
	summary_day = PanelKit.plate(v, "SHIFT REPORT")
	summary_rows = VBoxContainer.new()
	summary_rows.add_theme_constant_override("separation", 3)
	summary_rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(summary_rows)
	var close := Button.new()
	close.text = "Close  [E]"
	close.custom_minimum_size.x = 112
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	close.pressed.connect(close_summary)
	v.add_child(close)


func _summary_row(text: String, value: String, color := PAPER) -> void:
	var row := HBoxContainer.new()
	summary_rows.add_child(row)
	_label(row, text, 13, color).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(row, value, 13, AMBER)


## What the shift made, then what the current lot still wants.
func _fill_summary() -> void:
	for row in summary_rows.get_children():
		summary_rows.remove_child(row)
		row.queue_free()
	summary_day.text = "DAY %d" % _summary.day
	_summary_row("Earned", "$" + GameState._thousands(_summary.earned))
	_summary_row("Parts in the Chute", str(_summary.delivered))
	_summary_row("Shells crushed", str(_summary.crushed))
	if _summary.overtime > 0.5:
		var o := int(_summary.overtime)
		_summary_row("Overtime  (unpaid)", "%d:%02d" % [o / 60, o % 60])
	var q := GameState.current_quota()
	if q.is_empty():
		return
	var gap := Control.new()
	gap.custom_minimum_size.y = 4
	summary_rows.add_child(gap)
	_label(summary_rows, q.title, 11, AMBER)
	var rule := ColorRect.new()
	rule.color = Color("63746a")
	rule.custom_minimum_size.y = 1
	summary_rows.add_child(rule)
	for t in q.tasks:
		_summary_row(GameState.task_label(t), _goal_progress(t), Color("b0bfb5"))


func close_summary() -> void:
	if not summary_panel.visible:
		return
	summary_panel.visible = false
	_leave_panel()


func _on_clocked_out(_day: int, summary: Dictionary) -> void:
	if GameState.all_quotas_done():
		return
	_summary = summary
	_fill_summary()
	summary_panel.visible = true
	_enter_panel()


func _process(delta: float) -> void:
	_update_shift(delta)
	# Cash counts up rather than jumping.
	if absf(_shown_cash - GameState.cash) > 0.5:
		_shown_cash = lerpf(_shown_cash, GameState.cash, minf(delta * 8.0, 1.0))
	else:
		_shown_cash = GameState.cash
	cash_label.text = "$%d" % roundi(_shown_cash)
	hands_label.offset_top = -145 if subtitle_panel.visible else -70
	hands_label.offset_bottom = hands_label.offset_top + 18
	if shop.visible:
		_refresh_shop_buttons()


func _unhandled_input(event: InputEvent) -> void:
	if Playtest.visible:
		return
	if event.is_action_pressed(&"pause"):
		if pause.visible and controls.visible:
			_show_controls(false)
		elif shop.visible:
			close_shop()
		elif summary_panel.visible:
			close_summary()
		else:
			toggle_pause()
		get_viewport().set_input_as_handled()
	elif shop.visible and event.is_action_pressed(&"interact"):
		close_shop()
		get_viewport().set_input_as_handled()
	elif summary_panel.visible and event.is_action_pressed(&"interact"):
		close_summary()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_H:
		_hud_hidden = not _hud_hidden
		_menu_visibility()
	elif event is InputEventMouseButton and event.pressed and not shop.visible and not summary_panel.visible and not pause.visible:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_prop_line(text: String, _duration: float) -> void:
	subtitle_panel.text = text
	subtitle_panel.show()


func _refresh_hands() -> void:
	if player == null or player.held.is_empty():
		hands_label.text = ""
		return
	var names := PackedStringArray()
	for p in player.held:
		names.append(p.def.display_name)
	hands_label.text = ", ".join(names)


func _refresh_quota() -> void:
	var q := GameState.current_quota()
	if q.is_empty():
		quota_label.text = "Walk into the centre mouth"
		return
	var lines := PackedStringArray([q.title])
	for t in q.tasks:
		var prog := _goal_progress(t)
		lines.append(GameState.task_label(t) + ("   " + prog if prog else ""))
	quota_label.text = "\n".join(lines)
	if summary_panel.visible:  # Gofers can still be finishing their deliveries
		_fill_summary()


func _goal_progress(task: Dictionary) -> String:
	var target := GameState.task_target(task)
	if GameState.is_task_done(task):
		return "DONE"
	if target >= 1000:
		return "%d%%" % floori(100.0 * GameState.task_progress(task) / target)
	return "%d/%d" % [GameState.task_progress(task), target] if target > 1 else ""


# --- Shop -----------------------------------------------------------------------

const PanelKit = preload("res://scripts/ui/workshop_panel.gd")
var _owned_filter: CheckButton
var _hud_hidden := false
## Nothing on screen but the view while the player is inside the mouth.
var in_tunnel := false:
	set(on):
		if on != in_tunnel:
			in_tunnel = on
			_menu_visibility()


func _menu_visibility() -> void:
	var playing := not shop.visible and not summary_panel.visible and not pause.visible and not in_tunnel
	for element in [cash_label, hands_label, shift_label, boosts, prompt, ring]:
		element.visible = playing
	quota_label.visible = playing and not _hud_hidden


func _build_shop(root: Control) -> void:
	shop = PanelContainer.new()
	PanelKit.mount(shop, preload("res://assets/ui/counter.png"))
	_place(shop, Vector2(0.5, 0.5), Rect2(-280, -232, 560, 373))
	shop.visible = false
	root.add_child(shop)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	shop.add_child(v)
	shop_cash = PanelKit.plate(v, "PARTS COUNTER")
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
	shop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(shop_scroll)
	shop_list = VBoxContainer.new()
	shop_list.add_theme_constant_override("separation", 6)
	shop_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shop_scroll.add_child(shop_list)
	var bottom := HBoxContainer.new()
	v.add_child(bottom)
	var owned := CheckButton.new()
	_owned_filter = owned
	owned.text = "Show owned"
	owned.add_theme_font_size_override("font_size", 11)
	owned.add_theme_color_override("font_color", PAPER)
	owned.add_theme_color_override("font_hover_color", AMBER)
	owned.add_theme_color_override("font_pressed_color", PanelKit.INK)
	owned.button_pressed = shop_show_owned
	owned.toggled.connect(func(on):
		shop_show_owned = on
		_rebuild_shop())
	bottom.add_child(owned)
	var close := Button.new()
	close.text = "Close  [E]"
	close.custom_minimum_size.x = 112
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer)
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
	_owned_filter.visible = shop_tab != &"fleet"
	shop_list.add_theme_constant_override("separation", 4 if shop_tab == &"fleet" else 6)
	if shop_tab == &"fleet":
		_build_fleet()
		_refresh_shop_buttons()
		return
	var groups := Catalogue.grouped(GameState.shop_items(), shop_tab, shop_show_owned)
	if groups.is_empty():
		var none := _label(shop_list, "No stock", 11, Color(0.7, 0.7, 0.65))
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for g in groups:
		if g != groups[0]:
			var gap := Control.new()
			gap.custom_minimum_size = Vector2(0, 4)
			shop_list.add_child(gap)
		var head := _label(shop_list, String(g[0]).to_upper(), 11, AMBER)
		head.set_meta(&"heading", true)
		var rule := ColorRect.new()
		rule.color = Color("63746a")
		rule.custom_minimum_size = Vector2(0, 1)
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shop_list.add_child(rule)
		for item in g[1]:
			shop_list.add_child(_shop_row(item))
	_refresh_shop_buttons()


func _build_fleet() -> void:
	GameState.sync_fleet()
	if GameState.fleet.is_empty():
		var empty := _label(shop_list, "No Gofers hired", 13, PAPER)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for i in GameState.active_fleet_size():
		var row := HBoxContainer.new()
		shop_list.add_child(row)
		var cost := GameState.refit_price(i)
		var number := _label(row, "G-%02d" % (i + 1), 12, PAPER)
		number.custom_minimum_size.x = 46
		var fee := _label(row, "Free" if cost == 0 else "$" + GameState._thousands(cost), 11, AMBER if cost else Color("a5b8ab"))
		fee.custom_minimum_size.x = 57
		for role in GameState.ROLES:
			var choice := Button.new()
			row.add_child(choice)
			choice.text = role
			choice.custom_minimum_size = Vector2(85, 27)
			choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var current: bool = GameState.fleet[i] == role
			choice.toggle_mode = true
			choice.button_pressed = current
			choice.disabled = current or not GameState.can_fit(role) or GameState.cash < cost
			if current:
				PanelKit.selected(choice, role)
			choice.pressed.connect(_fit_role.bind(i, role))


func _fit_role(i: int, role: String) -> void:
	if GameState.fit(i, role):
		Sfx.play_2d(&"purchase", -5.0)
	var scroll := shop_scroll.scroll_vertical
	_rebuild_shop()
	shop_scroll.set_deferred("scroll_vertical", scroll)


func _shop_row(item: Resource) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.set_meta(&"item", item.id)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var name_line := HBoxContainer.new()
	name_line.add_theme_constant_override("separation", 10)
	info.add_child(name_line)
	var title := _label(name_line, item.display_name, 13, PAPER)
	if GameState.is_wanted(item.id):
		_label(name_line, "ON THE BOARD", 11, AMBER).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title.set_meta(&"base", item.display_name)
	var d := _label(info, item.description, 11, Color("b0bfb5"))
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(330, 0)
	var b := Button.new()
	b.custom_minimum_size = Vector2(100, 30)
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
	shop_cash.text = "$" + GameState._thousands(GameState.cash)
	var items := GameState.shop_items()
	for tab in Catalogue.TABS:
		if tab == &"fleet":
			shop_tab_buttons[tab].text = "FLEET    %02d / %02d" % [GameState.active_fleet_size(), GameState.fleet_limit()]
			continue
		var n := Catalogue.affordable(items, tab)
		shop_tab_buttons[tab].text = Catalogue.TAB_TITLES[tab] + ("  (%d)" % n if n > 0 else "")
	for row in shop_rows():
		var b: Button = row.get_child(1)
		var id: StringName = b.get_meta(&"item")
		var title: Label = row.get_child(0).get_child(0).get_child(0)
		var max_lv := GameState.max_level(id)
		if max_lv > 1:
			title.text = "%s  (%d/%d)" % [title.get_meta(&"base"), GameState.active_fleet_size() if id == &"gofer" else GameState.level(id), max_lv]
		row.modulate.a = 0.55 if GameState.is_maxed(id) else 1.0
		if GameState.is_maxed(id):
			b.text = "Owned" if max_lv == 1 else "Maxed"
			b.disabled = true
		else:
			b.text = "$%s" % GameState._thousands(GameState.price_of(id))
			b.disabled = GameState.cash < GameState.price_of(id)


func open_shop() -> void:
	summary_panel.visible = false
	shop.visible = true
	_rebuild_shop()
	_enter_panel()


func close_shop() -> void:
	shop.visible = false
	_leave_panel()
	shop_closed.emit()


## Hands the mouse and Prop's captions over to a panel, and stops the player.
func _enter_panel() -> void:
	subtitle_panel.offset_top = -88
	subtitle_panel.offset_bottom = -12
	Prop.shopping = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_menu_visibility()
	if player:
		player.input_enabled = false


func _leave_panel() -> void:
	subtitle_panel.offset_top = -121
	subtitle_panel.offset_bottom = -41
	_menu_visibility()
	Prop.shopping = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if player:
		player.input_enabled = true


# --- Pause --------------------------------------------------------------------------

func _build_pause(root: Control) -> void:
	pause = PanelContainer.new()
	PanelKit.mount(pause, preload("res://assets/ui/pause.png"))
	_place(pause, Vector2(0.5, 0.5), Rect2(-160, -181, 320, 362))
	pause.visible = false
	pause.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(pause)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	settings = v
	pause.add_child(v)
	PanelKit.plate(v, "SHIFT PAUSED")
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
	v.add_child(AudioSettings.new())
	# The game saves at clock-in and clock-out. Quitting mid-shift loses that shift.
	for entry in [["Resume", toggle_pause], ["Controls", _show_controls.bind(true)],
			["New game (wipes save)", func(): toggle_pause(); new_game_requested.emit()],
			["Quit (lose current shift)", func():
				if not GameState.shift_active:
					GameState.save_game()
				get_tree().quit()]]:
		var b := Button.new()
		b.text = entry[0]
		if b.text.begins_with("Quit"):
			pause.visibility_changed.connect(func():
				b.text = "Quit (lose current shift)" if GameState.shift_active else "Save & quit")
		b.custom_minimum_size = Vector2(0, 26)
		b.pressed.connect(entry[1])
		v.add_child(b)


	controls = VBoxContainer.new()
	controls.add_theme_constant_override("separation", 3)
	pause.add_child(controls)
	PanelKit.plate(controls, "CONTROLS")
	for data in [["ACTION","KEYS","PAD"],["Move","WASD / arrows","Left stick"],["Look","Mouse","Right stick"],
			["Sprint","Shift","L3"],["Jump","Space","A"],["Unbolt","Hold LMB","Hold RT"],
			["Use / lift","E / F","X"],["Drop / throw","Q / RMB","B / RB"],["Tools","1–6 / wheel","D-pad L/R"],
			["Coffee","R","Y"],["Overdrive","T","LB"],["Goals","H","—"],["Fullscreen","F11","—"],["Pause","Esc / P","Start"],["Report / ZIP","F9 / F10","—"]]:
		var row := HBoxContainer.new()
		controls.add_child(row)
		for i in 3:
			var label := _label(row, data[i], 11, AMBER if data[0] == "ACTION" else PAPER)
			label.custom_minimum_size.x = [94,103,78][i]
	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(_show_controls.bind(false))
	controls.add_child(back)
	controls.hide()


func _show_controls(on: bool) -> void:
	settings.visible = not on
	controls.visible = on
	if on:
		controls.get_child(-1).grab_focus()
	elif pause.visible:
		settings.get_child(-3).grab_focus()


func toggle_pause() -> void:
	_show_controls(false)
	pause.visible = not pause.visible
	_menu_visibility()
	get_tree().paused = pause.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if pause.visible else Input.MOUSE_MODE_CAPTURED
