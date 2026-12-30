class_name TorchRule
extends AreaRule
## The Undercroft's rule: NEVER LET YOUR TORCH DIE IN AN UNLIT SECTION.
##
## The torch (UndercroftTorch) drains whenever you stand in the dark and charges at the lit
## pillars. If it hits zero while you're in the dark, you get GRACE seconds of black, with
## something coming closer, to reach light. Then the dark takes you and the shift is lost.
##
## What the scheduler adds (the "warning" part of the rule): once or twice a shift a bank of
## sodium lights fails, so a lit section you were relying on goes dark for a while. The
## lamps buzz and stutter first. While a section is out the director stays quiet.

const GRACE := 4.0
## How long a failed section stays dark.
const OUT_TIME := Vector2(40.0, 65.0)
## Seconds of stutter before the section goes.
const STUTTER := 3.0
const SETTLE_TIME := 20.0

var undercroft: Node
var torch: UndercroftTorch
var player: Node3D
var dark_section := ""
var section_time_left := 0.0
var grace_left := -1.0

var _area_time := 0.0
var _steps: Array = []
var _breath: AudioStreamPlayer


func _init() -> void:
	name = "TorchRule"
	reason_id = &"dark"
	fail_text = "Your torch died in the dark. The dark took you."
	first_day = 1
	min_delay = 50.0
	end_margin = 50.0


func setup(p_undercroft: Node, p_torch: UndercroftTorch, p_player: Node3D) -> void:
	undercroft = p_undercroft
	torch = p_torch
	player = p_player
	torch.died_in_dark.connect(_on_died)
	torch.rescued.connect(_on_rescued)
	torch.low_battery.connect(func():
		if not Prop.is_speaking() and torch.in_area():
			if not Prop.event("torch_low_first"):
				Prop.event_random("torch_low"))


func _count_for_day(day: int) -> int:
	return 2 if day >= 4 and _rng.randf() < 0.5 else 1


func _in_area() -> bool:
	return player != null and undercroft != null and undercroft.owns_point(player.global_position)


func _can_trigger() -> bool:
	return _in_area() and _area_time >= SETTLE_TIME and grace_left < 0.0 and not undercroft.failable_sections().is_empty()


func _trigger() -> void:
	# Prefer the section the player is in or nearest to: it's the one they're counting on.
	var options: Array = undercroft.failable_sections()
	var near: String = undercroft.section_at(player.global_position)
	dark_section = near if near in options else options.pick_random()
	section_time_left = STUTTER + _rng.randf_range(OUT_TIME.x, OUT_TIME.y)
	undercroft.fail_section(dark_section, STUTTER)
	warn()
	var first: bool = not GameState.flags.get("torch_rule.section_seen", false)
	GameState.flags["torch_rule.section_seen"] = true
	if first:
		Prop.event("section_out_first")
	elif not Prop.is_speaking():
		Prop.event_random("section_out")


func _process(delta: float) -> void:
	_area_time = _area_time + delta if _in_area() else 0.0
	super(delta)
	if active and dark_section != "" and grace_left < 0.0:
		section_time_left -= delta
		if section_time_left <= 0.0:
			_restore_section()
	if grace_left >= 0.0:
		_tick_grace(delta)


func _restore_section() -> void:
	if dark_section != "":
		undercroft.restore_section(dark_section)
	dark_section = ""
	if active:
		resolve()


func _cancel() -> void:
	_schedule.clear()
	if dark_section != "":
		undercroft.restore_section(dark_section)
		dark_section = ""
	if active and grace_left < 0.0:
		resolve()


# --- The torch dies ------------------------------------------------------------------------

func _on_died() -> void:
	if not GameState.shift_active or (director and director.has_failed) or grace_left >= 0.0:
		return
	grace_left = GRACE
	if not active:
		warn()
	Sfx.tension = 1.0
	_breath = HorrorSounds.play_loop_2d(&"dread_swell", -4.0)
	add_child(_breath)
	# Footsteps in the dark, closing from somewhere behind.
	_steps.clear()
	for i in 6:
		_steps.append(GRACE * (0.15 + 0.14 * i))


func _tick_grace(delta: float) -> void:
	var before := GRACE - grace_left
	grace_left -= delta
	var now := GRACE - grace_left
	for at in _steps:
		if at > before and at <= now and player:
			var back: Vector3 = player.camera.global_basis.z if "camera" in player and player.camera else Vector3.BACK
			back.y = 0.0
			var dist := lerpf(7.0, 1.2, now / GRACE)
			Sfx.play_3d(&"step", player.global_position + back.normalized() * dist, 2.0 + 4.0 * now / GRACE, 0.7, 0.05)
	if grace_left <= 0.0:
		grace_left = -1.0
		_taken()


func _on_rescued() -> void:
	if grace_left < 0.0:
		return
	grace_left = -1.0
	_stop_breath()
	Sfx.tension = 0.0
	if active and dark_section == "":
		resolve()
	if not Prop.is_speaking():
		Prop.event_random("torch_rescued")


func _taken() -> void:
	_stop_breath()
	if not GameState.shift_active or (director and director.has_failed):
		return
	if "input_enabled" in player:
		player.input_enabled = false
	Sfx.play_2d(&"gullet_bite", 3.0, 1.0, &"SFX")
	if player.has_method(&"add_shake"):
		player.add_shake(1.0)
	if not active:
		warn()
	break_rule(fail_text)


func _stop_breath() -> void:
	if _breath and is_instance_valid(_breath):
		_breath.queue_free()
	_breath = null
