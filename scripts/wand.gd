@tool
class_name Wand
extends Item

signal charges_changed

## `-1` means "not initialised yet; use [member WandData.max_charges]".
@export var charges: int = -1
@export var has_been_used: bool = false


func _ready() -> void:
	super._ready()


func get_charges() -> int:
	if charges < 0:
		if data is WandData:
			charges = maxi(0, (data as WandData).max_charges)
		else:
			charges = 10
	return charges


func has_charges() -> bool:
	return get_charges() > 0


func consume_charge() -> bool:
	if not has_charges():
		return false
	charges -= 1
	has_been_used = true
	charges_changed.emit()
	return true


func mark_used() -> void:
	if has_been_used:
		return
	has_been_used = true
	charges_changed.emit()


func get_panel_name() -> String:
	if has_been_used:
		return "%s (%d)" % [get_display_name(), get_charges()]
	return get_display_name()


func is_same_stack_as(other: Item) -> bool:
	return other == self
