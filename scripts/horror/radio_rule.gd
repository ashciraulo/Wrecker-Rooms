class_name RadioRule
extends AreaRule
## The Workshop's rule: KEEP THE RADIO ON.
##
## From day 2 the radio cuts out once or twice a shift: a last burst of static, then the
## room goes quiet apart from the growths the music was covering, and footsteps that come
## closer each time. The player has WINDOW
## seconds to walk to the bench and switch it back on. If they don't, the lights die and
## something is standing right in front of them.

const WINDOW := 30.0
## The very first outage gives more time, while the player learns the rule.
const FIRST_WINDOW := 45.0
## Seconds after the radio is switched back on before it can cut out again.
const REARM_GAP := 120.0

var radio: WorkshopRadio
var player: Node3D
var time_left := 0.0
var window := WINDOW
var footstep_spots: Array[Vector3] = []

var _step_timer := 0.0
var _step_from := Vector3.ZERO
var _body: StaticBody3D
var _swell: AudioStreamPlayer


func _init() -> void:
	name = "RadioRule"
	reason_id = &"radio"
	fail_text = "The radio went quiet, and you let it."
	first_day = 2
	min_delay = 40.0
	# Never straight back off after the player has walked over and switched it on.
	rearm_gap = REARM_GAP


func setup(p_radio: WorkshopRadio, p_player: Node3D) -> void:
	radio = p_radio
	player = p_player
	# Something to look at and press: the radio itself.
	_body = StaticBody3D.new()
	_body.name = "RadioSwitch"
	_body.collision_layer = Greybox.LAYER_WORLD
	_body.collision_mask = 0
	_body.set_meta(&"interact_target", self)
	radio.add_child(_body)
	Greybox.box_shape(_body, Vector3(0, -0.05, 0), Vector3(0.34, 0.3, 0.55))


func _count_for_day(day: int) -> int:
	return 2 if day >= 4 and _rng.randf() < 0.5 else 1


func _can_trigger() -> bool:
	# Only while the player is in the Workshop: from any other area they couldn't hear it or get back in time.
	if player != null and Workshop.area_id_at(player.global_position) != &"workshop":
		return false
	return radio != null and radio.is_on


func _trigger() -> void:
	var first: bool = not GameState.flags.get("radio_rule.seen", false)
	GameState.flags["radio_rule.seen"] = true
	window = FIRST_WINDOW if first else WINDOW
	time_left = window
	radio.power_off()
	_announce_outage()
	_step_timer = 2.5
	_step_from = _far_spot()
	warn()
	if first:
		later(2.5, func(): if active: Prop.event("radio_first_outage"))


func _process(delta: float) -> void:
	super(delta)
	if not active:
		return
	time_left -= delta
	var urgency := 1.0 - time_left / window
	Sfx.tension = maxf(Sfx.tension, clampf(urgency * 1.1, 0.0, 1.0))
	# A swell that is heard anywhere in the room and keeps rising until the radio is back on.
	# It starts late, so the first thing heard in the silence is the growths.
	if _swell:
		_swell.volume_db = lerpf(-45.0, 1.0, pow(urgency, 0.9))
		_swell.pitch_scale = lerpf(0.85, 1.3, urgency)
	# Footsteps from somewhere out of sight, closing in, faster near the end.
	_step_timer -= delta
	if _step_timer <= 0.0:
		_step_timer = lerpf(3.2, 0.9, urgency)
		_footstep(urgency)
	if time_left <= 0.0:
		_fail()


func _footstep(urgency: float) -> void:
	if player == null:
		return
	var behind := player.global_position
	if "camera" in player and player.camera:
		var back: Vector3 = player.camera.global_basis.z
		back.y = 0.0
		behind += back.normalized() * 2.0
	var pos := _step_from.lerp(behind, clampf(urgency * 1.15, 0.0, 1.0))
	Sfx.footstep(pos, lerpf(2.0, 8.0, urgency), 0.6, 0.05)


## The outage has to be noticed from anywhere in the room: a loud 2D crackle and a thud
## as the power drops, the lights dip, a caption, and the dread swell starts.
func _announce_outage() -> void:
	Sfx.play_2d(&"radio_skip", 2.0, 0.7, &"SFX")
	Sfx.play_2d(&"clunk", -2.0, 0.5, &"SFX")
	var blackout: Blackout = get_parent().get_node_or_null("Blackout")
	if blackout:
		blackout.stutter(0.9)
	if director and director.failure_screen:
		director.failure_screen.caption("The radio has gone quiet.", 4.0)
	_stop_swell()
	_swell = HorrorSounds.play_loop_2d(&"dread_swell", -45.0)
	add_child(_swell)


func _stop_swell() -> void:
	if _swell and is_instance_valid(_swell):
		var s := _swell
		var tw := s.create_tween()
		tw.tween_property(s, "volume_db", -60.0, 0.6)
		tw.tween_callback(s.queue_free)
	_swell = null


func _far_spot() -> Vector3:
	if footstep_spots.is_empty() or player == null:
		return Vector3(0, 0, -7)
	var best: Vector3 = footstep_spots[0]
	for s in footstep_spots:
		if s.distance_to(player.global_position) > best.distance_to(player.global_position):
			best = s
	return best


func _fail() -> void:
	var p := player
	active = false
	_stop_swell()
	if director:
		director.end_threat(name)
		director.has_failed = true  # holds every other threat while the scare plays
		var blackout: Blackout = get_parent().get_node_or_null("Blackout")
		if blackout:
			blackout.all_off()
		await director.jumpscare(p)
		director.has_failed = false
		director.fail(reason_id, fail_text)
	broken.emit()


# --- Interaction ------------------------------------------------------------------------

func get_prompt(_p) -> String:
	if active:
		return "[E] Switch the radio back on"
	return "Prop's station. KEEP IT ON."


func interact(_p) -> void:
	if not active:
		radio.skip()
		return
	radio.power_on()
	_stop_swell()
	Sfx.play_3d(&"ui_click", radio.global_position, 0.0, 0.8, 0.05)
	Sfx.tension = 0.0
	resolve()
	if not Prop.is_speaking():
		Prop.event_random("radio_back")


func _cancel() -> void:
	_stop_swell()
	super()
	if radio and not radio.is_on:
		radio.power_on()


## Runs fn after a delay, unless this node is gone by then.
func later(seconds: float, fn: Callable) -> void:
	var tw := create_tween()
	tw.tween_interval(seconds)
	tw.tween_callback(fn)
