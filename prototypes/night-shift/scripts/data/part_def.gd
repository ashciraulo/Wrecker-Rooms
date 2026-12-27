class_name PartDef
extends Resource
## One removable part of a car: its greybox shape, where its bolts are, and what it pays.

enum Weight { LIGHT, MEDIUM, HEAVY }

@export var id: StringName
@export var display_name: String = ""
## "box", "wheel" (cylinder on the Z axis), "pipe" (cylinder on the X axis), "seat"
@export var shape: String = "box"
@export var size: Vector3 = Vector3.ONE
@export var position: Vector3 = Vector3.ZERO
@export var color: Color = Color(0.6, 0.6, 0.6)
@export var weight: Weight = Weight.MEDIUM
@export var value: int = 5
## Bolt positions in the part's local space.
@export var bolts: PackedVector3Array = PackedVector3Array()
## Direction the bolt heads face, in the part's local space.
@export var bolt_normal: Vector3 = Vector3.UP
## Part ids that must come off before this part's bolts can be worked.
@export var requires: PackedStringArray = PackedStringArray()
## Upgrade id needed to carry this part (e.g. "engine_hoist"), or empty.
@export var needs_upgrade: StringName = &""
## Stat key bumped when this part reaches the Chute (e.g. "wheels").
@export var category: StringName = &""


func hand_slots() -> int:
	return 1 if weight == Weight.LIGHT else 2


func mass() -> float:
	match weight:
		Weight.LIGHT: return 4.0
		Weight.MEDIUM: return 12.0
		_: return 60.0
