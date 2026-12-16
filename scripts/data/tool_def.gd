class_name ToolDef
extends Resource
## A wrecking tool. Speed multiplies bolt removal; bolts_at_once is the "dual" factor.

@export var id: StringName
@export var display_name: String = ""
@export var tier: int = 1
@export var speed: float = 1.0
@export var bolts_at_once: int = 1
@export var chains: bool = false
@export var price: int = 0
@export_multiline var description: String = ""
@export var color: Color = Color(0.7, 0.7, 0.72)
