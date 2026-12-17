class_name CarDef
extends Resource
## A car body type: the fixed shell pieces plus the parts that unbolt from it.

@export var id: StringName
@export var display_name: String = ""
@export var body_color: Color = Color(0.55, 0.2, 0.15)
## Shell boxes as [center, size] pairs, flattened: center0, size0, center1, size1...
@export var shell_boxes: PackedVector3Array = PackedVector3Array()
@export var parts: Array[PartDef] = []
## Fraction of bolts rusted solid (they need the angle grinder; see Bolt.rusted).
@export var rust: float = 0.0
## Fraction of bolts glued down (they need the crowbar; see Bolt.glued).
@export var glue: float = 0.0
## Cash paid for crushing the stripped shell.
@export var shell_value: int = 15
## Body dimensions for bodies made by tools/make_cars.gd (length, width, cabin_front,
## cabin_rear, floor_y, belt_y, roof_y, style). PartLook uses them to dress the shell.
## Body dimensions and style for CarBody (scripts/visual/car_body.gd), which draws the visible body.
@export var body: Dictionary = {}


func get_part(part_id: StringName) -> PartDef:
	for p in parts:
		if p.id == part_id:
			return p
	return null


func total_value() -> int:
	var v := shell_value
	for p in parts:
		v += p.value
	return v


func total_bolts() -> int:
	var n := 0
	for p in parts:
		n += p.bolts.size()
	return n
