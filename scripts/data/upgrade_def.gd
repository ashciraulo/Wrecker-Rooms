class_name UpgradeDef
extends Resource
## An upgrade sold in the shop that isn't a tool. One-off (max_level 1) or repeatable,
## where each level costs price * price_growth ^ level.

@export var id: StringName
@export var display_name: String = ""
@export var price: int = 0
@export_multiline var description: String = ""
@export var max_level: int = 1
@export var price_growth: float = 1.0
## Another upgrade that must be owned before this one shows in the shop.
@export var requires: StringName = &""
## Quota set index that must be reached before this shows in the shop. With min_area set,
## it counts sets from that area's first one instead (see GameState.quota_unlocks).
@export var min_quota: int = 0
## Area id ("assembly"...) whose first quota set must be reached before this shows, or "".
@export var min_area: String = ""
## Counts towards full automation (the Hostile Takeover ending needs every one at max level).
@export var automation: bool = false
## Catalogue tab: &"items" (things you buy: tools, gear, helpers, keys) or &"skills" (upgrades
## to something you already have). See Catalogue.
@export var shop_tab: StringName = &"items"
## Heading the item sits under in its tab (one of Catalogue.GROUPS[shop_tab]).
@export var shop_group: String = ""


func price_at(level: int) -> int:
	return int(round(price * pow(price_growth, level) / 10.0)) * 10
