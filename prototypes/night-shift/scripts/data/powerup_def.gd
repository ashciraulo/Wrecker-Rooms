class_name PowerupDef
extends Resource
## A powerup usable once per shift. Owning the upgrade `id` unlocks it; the repeatable
## upgrades `<id>_duration` and `<id>_strength` improve it.

@export var id: StringName
@export var display_name: String = ""
## Input action that fires it.
@export var action: StringName = &"powerup_1"
@export var key_label: String = "R"
@export var base_duration: float = 30.0
@export var duration_per_level: float = 15.0
## Multiplier while active (e.g. 1.5 = 50% faster).
@export var base_strength: float = 1.5
@export var strength_per_level: float = 0.25


func duration(duration_level: int) -> float:
	return base_duration + duration_per_level * duration_level


func strength(strength_level: int) -> float:
	return base_strength + strength_per_level * strength_level
