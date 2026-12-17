class_name Backrooms
extends Node3D
## The backrooms layer over the whole game: things that disorient rather than threaten.
## Added by the Workshop after all the horror, so it can hand its scares to the one
## HorrorDirector (which spaces them out with everything else).
##   ExitHallway   a roller door that opens onto an endless hallway with exit signs
##   Levitation    parts taken off cars float
##   Oddities      the room stretching, a door that isn't there, echoing steps, silence
##   LiminalLook   backrooms pockets and yellow partitions in every area
##   Detours       a passage to an area sometimes turns into a long winding hallway

## Where the exit hallway's roller door is: the left of the three in the Workshop's back
## wall. Local -Z of the hallway points away from the room.
const EXIT_DOOR := Vector3(-6, 0, -8.0)

var workshop: Node3D
var exit_hallway: ExitHallway
var levitation: Levitation
var oddities: Oddities
var look: LiminalLook
var detours: Detours
var director: HorrorDirector


func _init(p_workshop: Node3D = null) -> void:
	workshop = p_workshop
	name = "Backrooms"


func _ready() -> void:
	if workshop == null:
		workshop = get_parent()
	exit_hallway = ExitHallway.new(workshop)
	exit_hallway.position = EXIT_DOOR
	add_child(exit_hallway)
	levitation = Levitation.new(workshop)
	add_child(levitation)
	oddities = Oddities.new(workshop)
	add_child(oddities)
	look = LiminalLook.new(workshop)
	add_child(look)
	detours = Detours.new(workshop)
	add_child(detours)
	var wh := workshop.get_node_or_null("Horror")
	director = wh.director if wh and "director" in wh else HorrorDirector.find(get_tree())
	if director:
		_register(wh)


func _register(wh: Node) -> void:
	var events := {
		&"parts_float": [levitation.float_seen, 1.1, 2, 100.0],
		&"parts_float_behind": [levitation.float_behind, 0.8, 3, 180.0],
		&"parts_float_all": [levitation.float_all, 0.5, 4, 420.0],
		&"room_stretch": [oddities.stretch, 0.6, 2, 240.0],
		&"phantom_door": [oddities.phantom_door, 0.7, 3, 300.0],
		&"steps_linger": [oddities.echo_steps, 0.6, 2, 300.0],
		&"silence": [oddities.silence, 0.5, 1, 240.0],
	}
	for id in events:
		var e: Array = events[id]
		var fn: Callable = e[0]
		# Nothing while the Overtime is out on the floor (the room's cues all point at it),
		# or while the player is in the exit hallway or a detour.
		director.register_event(id, func() -> bool: return _calm(wh) and fn.call(), e[1], e[2], e[3])


func _calm(wh: Node) -> bool:
	if exit_hallway.player_inside() or detours.active:
		return false
	if wh and "lurker" in wh and wh.lurker != null and is_instance_valid(wh.lurker) and wh.lurker.state != &"gone":
		return false
	return true
