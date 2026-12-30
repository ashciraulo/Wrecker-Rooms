class_name GrowthSounds
extends Node3D
## The growths can be heard: a wet bed, a gut that joins in later, and squelches from the
## tissue itself. The radio is what covers them. While music plays they are held down to
## COVERED_DB. When it stops (an outage, or the gap between two songs) they come up to
## EXPOSED_DB. Early on only the silence gives them away. By the last stages no song is
## loud enough. Everything runs through the Growths bus, so those two tables are the mix.

## Bus level for stages 0 to 8. tests/growth_mix.tscn measures both against the music.
const EXPOSED_DB := [-19.0, -18.5, -18.0, -17.0, -15.5, -13.0, -11.5, -10.5, -10.0]
const COVERED_DB := [-50.0, -48.0, -44.0, -40.0, -31.0, -25.0, -18.5, -15.0, -12.5]
## Seconds between squelches at the first and last stage.
const GAP_EARLY := Vector2(1.6, 4.0)
const GAP_LATE := Vector2(0.25, 0.9)
## Ears take a moment to notice what the music was hiding.
const EXPOSE_TIME := 1.8
const COVER_TIME := 0.6
## Seconds a new stage takes to grow in, and how much louder it is while it does.
const GROW_TIME := 6.0
const GROW_DB := 7.0
## Inside the tunnel it is all around, but leaves room for the closing music.
const TUNNEL_DB := -4.0
## Before anything shows, it is already moving: behind the Chute and inside the walls.
const HIDDEN := [Vector3(-6.5, 1.6, 7.9), Vector3(-9.9, 2.5, -4), Vector3(9.9, 2.8, -3), Vector3(0, 4.9, -6)]

var radio: WorkshopRadio
var map: GrowthMap
var wet: AudioStreamPlayer
var gut: AudioStreamPlayer
## The stage being heard. Slides up to the real one while the new growth swells.
var level := -1.0
## 1 while the music hides the growths, 0 once it has been gone for a moment.
var cover := 1.0
## How far into the tunnel the player is, 0 to 1. On the way out this lets go of them.
var deep := 0.0
var _surge := 0.0
var _next := 1.0
var _muffle: AudioEffectLowPassFilter
var _rng := RandomNumberGenerator.new()


func _init(p_radio: WorkshopRadio = null) -> void:
	name = "GrowthSounds"
	radio = p_radio


func _ready() -> void:
	_rng.randomize()
	_muffle = AudioServer.get_bus_effect(AudioServer.get_bus_index(&"Growths"), 0)
	wet = Sfx.make_loop_2d(&"amb_growth_wet", -4.0, &"Growths")
	gut = Sfx.make_loop_2d(&"amb_growth_gut", -80.0, &"Growths")
	for bed in [wet, gut]:
		add_child(bed)
		if bed.stream:
			bed.play(_rng.randf_range(0.0, bed.stream.get_length() * 0.9))


func _process(delta: float) -> void:
	var stage := _stage()
	if radio:
		radio.set_stage(stage, level >= 0.0 and stage > level)
	if level < 0.0 or stage < level:
		level = stage
	elif stage > level:
		_surge = 1.0
	level = move_toward(level, stage, delta / GROW_TIME)
	_surge = move_toward(_surge, 0.0, delta / 2.0)
	deep = map.takeover.throat.depth() if map and is_instance_valid(map.takeover) and map.takeover.throat else 0.0
	if radio:
		radio.presence = 1.0 - deep
	var covered := radio != null and radio.is_covering()
	cover = move_toward(cover, 1.0 if covered else 0.0, delta / (COVER_TIME if covered else EXPOSE_TIME))
	var idx := AudioServer.get_bus_index(&"Growths")
	AudioServer.set_bus_volume_db(idx, lerpf(loudness(level, cover) + GROW_DB * _surge, EXPOSED_DB[8] + TUNNEL_DB, deep))
	# Muffled by plaster at first, out in the open later.
	var age := maxf(level, 8.0 * deep)
	_muffle.cutoff_hz = 1600.0 * pow(5.5, age / 8.0)
	gut.volume_db = lerpf(-30.0, -2.0, clampf((age - 2.0) / 4.0, 0.0, 1.0))
	_next -= delta
	if _next <= 0.0:
		var t := age / 8.0
		_next = _rng.randf_range(lerpf(GAP_EARLY.x, GAP_LATE.x, t), lerpf(GAP_EARLY.y, GAP_LATE.y, t)) * (1.0 - 0.6 * _surge)
		squelch()


## Bus level at a stage (whole or part way), with the music covering it by `hidden` (0 to 1).
static func loudness(stage: float, hidden: float) -> float:
	var a := clampi(int(stage), 0, 8)
	var b := mini(a + 1, 8)
	var f := clampf(stage - a, 0.0, 1.0)
	return lerpf(lerpf(EXPOSED_DB[a], EXPOSED_DB[b], f), lerpf(COVERED_DB[a], COVERED_DB[b], f), hidden)


## One wet movement somewhere on the growths. Carries across the room, but keeps its direction.
func squelch() -> void:
	var at: Vector3 = HIDDEN.pick_random()
	var ear := get_viewport().get_camera_3d()
	if deep > 0.3 and ear:
		at = ear.global_position + Vector3(_rng.randf_range(-1.8, 1.8), _rng.randf_range(-1.5, 1.0), _rng.randf_range(-5.0, 5.0))
	elif map and not map.spots.is_empty():
		at = map.spots[_rng.randi() % map.spots.size()]
	var p := Sfx.play_3d(&"growth_squelch", at, _rng.randf_range(-6.0, 0.0), lerpf(1.05, 0.8, maxf(level / 8.0, deep)), 0.15, &"Growths")
	if p:
		p.unit_size = 9.0
		p.max_distance = 0.0
		p.attenuation_filter_db = -4.0


## The Takeover is built after the ambience, so look for it until it is there.
func _stage() -> int:
	if map == null:
		var takeover := get_node_or_null(^"../../Takeover")
		if takeover == null:
			return 0
		map = GrowthMap.new(takeover)
		add_child(map)
	return map.takeover.stage if is_instance_valid(map.takeover) else 0
