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
## Quota set index that must be reached before this shows in the shop. With min_area set,
## it counts sets from that area's first one instead (see GameState.quota_unlocks).
@export var min_quota: int = 0
## Item that must be owned before this shows in the shop.
@export var requires: StringName = &""
## Area id whose first quota set must be reached before this shows in the shop, or "".
@export var min_area: String = ""
