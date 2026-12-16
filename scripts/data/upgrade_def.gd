class_name UpgradeDef
extends Resource
## A one-off upgrade sold in the shop that isn't a tool (e.g. the engine hoist).

@export var id: StringName
@export var display_name: String = ""
@export var price: int = 0
@export_multiline var description: String = ""
