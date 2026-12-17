class_name PhoneRule
extends AreaRule
## The Showroom's rule: WHEN A PHONE RINGS, ANSWER IT.
##
## Once or twice a shift (while the player is in the Showroom) a desk phone rings in an
## office a few rooms away, its lamp blinking, louder the longer it goes. The player has
## WINDOW seconds to reach it and pick up; Prop is on the line, "just checking in". If
## nobody answers, the line goes dead, then the lights, and the voice is behind you.
## Leaving the Showroom while it rings ends the call quietly: you weren't on the floor.

const WINDOW := 25.0
## The very first call gives more time, while the player learns the rule.
const FIRST_WINDOW := 35.0
## Seconds the player must have been in the Showroom before a phone can ring.
const SETTLE_TIME := 15.0
## The ringing phone is this many rooms away (through the maze) when it can be.
const MIN_ROOMS := 2
const MAX_ROOMS := 4

var showroom: Showroom
var player: Node3D
var phone: ShowroomPhone
var time_left := 0.0
var window := WINDOW
var _inside_time := 0.0


func _init() -> void:
	name = "PhoneRule"
	reason_id = &"phone"
	fail_text = "The phone rang and rang. Prop was only checking in. Prop is still checking."
	first_day = 1
	min_delay = 50.0
	end_margin = 40.0
	rearm_gap = 90.0


func setup(p_showroom: Showroom, p_player: Node3D) -> void:
	showroom = p_showroom
	player = p_player
	for ph in showroom.phones:
		ph.answered.connect(_on_answered)


func _count_for_day(day: int) -> int:
	return 2 if day >= 3 and _rng.randf() < 0.6 else 1


func _in_showroom() -> bool:
	return player != null and showroom.owns_point(player.global_position)


func _can_trigger() -> bool:
	return showroom != null and _in_showroom() and _inside_time >= SETTLE_TIME


## A phone MIN_ROOMS..MAX_ROOMS rooms away if there is one, else the furthest one in reach.
func pick_phone() -> ShowroomPhone:
	var here := showroom.cell_at(player.global_position)
	var good: Array = []
	var best: ShowroomPhone = null
	var best_d := -1
	for ph in showroom.phones:
		var d := showroom.maze.distance(here, ph.cell)
		if d >= MIN_ROOMS and d <= MAX_ROOMS:
			good.append(ph)
		if d <= MAX_ROOMS and d > best_d:
			best_d = d
			best = ph
	if not good.is_empty():
		return good[_rng.randi() % good.size()]
	return best if best else showroom.phones[0]


func _trigger() -> void:
	start_call(pick_phone())


## Rings a phone (tests call this directly).
func start_call(ph: ShowroomPhone) -> void:
	var first: bool = not GameState.flags.get("phone_rule.seen", false)
	GameState.flags["phone_rule.seen"] = true
	phone = ph
	window = FIRST_WINDOW if first else WINDOW
	time_left = window
	phone.ring()
	warn()
	if first:
		Prop.event("phone_rule_intro")


func _process(delta: float) -> void:
	_inside_time = _inside_time + delta if _in_showroom() else 0.0
	super(delta)
	if not active or phone == null:
		return
	if not _in_showroom():
		# Off the floor: the call rings out on its own.
		_end_call()
		resolve()
		return
	time_left -= delta
	var urgency := 1.0 - time_left / window
	phone.set_loudness(urgency)
	Sfx.tension = maxf(Sfx.tension, clampf(urgency * 0.8, 0.0, 0.8))
	if time_left <= 0.0:
		_missed()


func _on_answered(ph: ShowroomPhone) -> void:
	if not active or ph != phone:
		return
	phone = null
	Sfx.tension = 0.0
	GameState.bump_stat(&"phones_answered")
	resolve()
	if not Prop.is_speaking():
		Prop.event_random("phone_answered")


## The line goes dead, the lights go, and something is behind you.
func _missed() -> void:
	var ph := phone
	_end_call()
	HorrorSounds.play(&"dial_tone", ph.global_position, 0.0, 0.5)
	for l in showroom.area_lights():
		l.visible = false
	if player and player.has_method(&"add_shake"):
		player.add_shake(0.6)
	HorrorSounds.play_2d(&"stinger", -2.0)
	get_tree().create_timer(1.2).timeout.connect(func():
		for l in showroom.area_lights():
			l.visible = true
		break_rule())


func _end_call() -> void:
	if phone:
		phone.stop()
	phone = null
	Sfx.tension = 0.0


func _cancel() -> void:
	_end_call()
	super()
