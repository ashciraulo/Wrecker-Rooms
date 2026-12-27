class_name Catalogue
extends RefCounted
## How the shop is laid out: two tabs, each split into headed groups. Tools (ToolDef) always
## go under Items > Tools; upgrades say where they go with UpgradeDef.shop_tab / shop_group.

const TABS: Array[StringName] = [&"items", &"skills", &"fleet"]
const TAB_TITLES := {&"items": "ITEMS & TOOLS", &"skills": "SKILLS", &"fleet": "FLEET"}
## Group headings per tab, in display order.
const GROUPS := {
	&"fleet": [],
	&"items": ["Tools", "Carrying", "Helpers", "Powerups", "Keys"],
	&"skills": ["Shifts", "Tools", "Coffee", "Overdrive", "Gofers", "Fresh cars"],
}


static func tab_of(item: Resource) -> StringName:
	if item is UpgradeDef:
		return item.shop_tab
	return &"items"


static func group_of(item: Resource) -> String:
	if item is UpgradeDef:
		return item.shop_group
	return "Tools"


## The given shop items for one tab, as [[heading, [items...]], ...] in display order. Groups
## with nothing in them are left out. Items keep their order within a group, except that
## maxed ones sink to the bottom (or are dropped unless show_owned).
static func grouped(items: Array, tab: StringName, show_owned: bool) -> Array:
	var out := []
	for heading in GROUPS[tab]:
		var open := []
		var owned := []
		for item in items:
			if tab_of(item) != tab or group_of(item) != heading:
				continue
			if GameState.is_maxed(item.id):
				owned.append(item)
			else:
				open.append(item)
		if show_owned:
			open.append_array(owned)
		if not open.is_empty():
			out.append([heading, open])
	return out


## How many items in a tab the player could buy right now.
static func affordable(items: Array, tab: StringName) -> int:
	var n := 0
	for item in items:
		if tab_of(item) == tab and not GameState.is_maxed(item.id) and GameState.cash >= GameState.price_of(item.id):
			n += 1
	return n
