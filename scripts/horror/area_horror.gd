class_name AreaHorror
extends Node3D
## Base for an area's horror (areas 3 onwards), on top of the Workshop's: one director, one
## blackout and one Overtime for the whole game (see WorkshopHorror). This base:
##   - darkens the area's own sky and ambient light while the Overtime is on, in step with
##     the blackout, and brings them back after
##   - gives the area Overtime entry points (add_entry), used while the player is near them
##   - registers the area's scares so they only play while the player is in the area
## Subclasses add their rule (an AreaRule) and scares in _setup(). Added by the Workshop in
## _add_area_horror(), after WorkshopHorror.

## The area's sky during the Overtime, as dark as the blackout takes it.
var dusk_ambient := 0.05
var dusk_bg := Color(0.02, 0.02, 0.025)

var workshop: Workshop
var area: WreckArea
var director: HorrorDirector
var overtime: OvertimeThreat
var blackout: Blackout
var _sky := {}
var _sky_tween: Tween
var _rng := RandomNumberGenerator.new()


func _init(p_workshop: Workshop = null, p_area: WreckArea = null) -> void:
	workshop = p_workshop
	area = p_area


func _ready() -> void:
	_rng.randomize()
	if name == "" or name.begins_with("@"):
		name = "%sHorror" % area.name
	var wh := workshop.get_node_or_null("Horror")
	director = wh.director if wh else HorrorDirector.find(get_tree())
	overtime = wh.overtime if wh else null
	blackout = wh.blackout if wh else null
	var env := area.env
	_sky = {"bg": env.background_color, "ambient": env.ambient_light_energy, "fog": env.fog_light_color,
		"light": area.key_light.light_energy if area.key_light else 0.0}
	if overtime:
		overtime.started.connect(_on_overtime_started)
		overtime.ended.connect(_on_overtime_ended)
	_setup()
	add_lurker_scares(self, wh, area.area_id, director, in_area)


## The Overtime sighting (OvertimeLurker) in an area: peeking round the player's car,
## standing out on the empty floor, crossing a gap, and from day 3 the charge. Always
## somewhere round the player, never at the far end of a room nobody looks at.
static func add_lurker_scares(owner: Node, wh: Node, zone: StringName, director: HorrorDirector, inside: Callable) -> void:
	if wh == null or director == null or not wh.has_method(&"lurk_in"):
		return
	var ok := func() -> bool: return owner.is_inside_tree() and inside.call() and not wh.lurker_out()
	var prefix := String(zone) + "_"
	director.register_event(StringName(prefix + "overtime_peek"), func() -> bool: return ok.call() and wh.lurk_in(OvertimeLurker.Mode.PEEK, zone), 0.9, 2, 150.0)
	director.register_event(StringName(prefix + "overtime_stand"), func() -> bool: return ok.call() and wh.lurk_in(OvertimeLurker.Mode.STAND, zone), 0.7, 2, 200.0)
	director.register_event(StringName(prefix + "overtime_cross"), func() -> bool: return ok.call() and wh.lurk_in(OvertimeLurker.Mode.CROSS, zone), 0.6, 2, 200.0)
	director.register_event(StringName(prefix + "overtime_charge"), func() -> bool: return ok.call() and wh.lurk_in(OvertimeLurker.Mode.CHARGE, zone), 0.4, 3, 400.0)


## Override: add the area's rule and scares.
func _setup() -> void:
	pass


func in_area() -> bool:
	return is_inside_tree() and area.is_inside_tree() and workshop.player != null and workshop.player_area() == area.area_id


func player() -> Player:
	return workshop.player


## Registers a director scare that only plays while the player is in this area.
func register(id: StringName, fn: Callable, weight := 1.0, min_day := 1, cooldown := 0.0) -> void:
	if director == null:
		return
	director.register_event(id, func() -> bool: return in_area() and fn.call(), weight, min_day, cooldown)


## A place (area space) the Overtime can walk in from while the player is in this area.
func add_entry(local_pos: Vector3) -> void:
	var m := Marker3D.new()
	m.position = local_pos
	m.add_to_group(&"overtime_entries")
	area.add_child(m)


func view_dot(pos: Vector3) -> float:
	var p := player()
	if p == null or p.camera == null:
		return 0.0
	return (-p.camera.global_basis.z).dot((pos - p.camera.global_position).normalized())


func later(seconds: float, fn: Callable) -> void:
	get_tree().create_timer(seconds).timeout.connect(fn)


# --- The Overtime in this area -----------------------------------------------------------

func _on_overtime_started() -> void:
	if not is_inside_tree():
		return
	_kill_sky()
	_sky_tween = create_tween().set_parallel(true)
	var env := area.env
	var t := OvertimeThreat.BLACKOUT_TIME
	var d := OvertimeThreat.CALL_DELAY
	_sky_tween.tween_property(env, "background_color", dusk_bg, t).set_delay(d)
	_sky_tween.tween_property(env, "fog_light_color", dusk_bg, t).set_delay(d)
	_sky_tween.tween_property(env, "ambient_light_energy", dusk_ambient, t).set_delay(d)
	if area.key_light:
		_sky_tween.tween_property(area.key_light, "light_energy", 0.0, t).set_delay(d)


func _on_overtime_ended() -> void:
	if not is_inside_tree():
		return
	_kill_sky()
	_sky_tween = create_tween().set_parallel(true)
	var env := area.env
	_sky_tween.tween_property(env, "background_color", _sky.bg, 1.5)
	_sky_tween.tween_property(env, "fog_light_color", _sky.fog, 1.5)
	_sky_tween.tween_property(env, "ambient_light_energy", _sky.ambient, 1.5)
	if area.key_light:
		_sky_tween.tween_property(area.key_light, "light_energy", _sky.light, 1.5)


func _kill_sky() -> void:
	if _sky_tween and _sky_tween.is_valid():
		_sky_tween.kill()
