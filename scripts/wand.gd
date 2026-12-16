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


func is_chargeable() -> bool:
	return true


func get_max_charges() -> int:
	if data is WandData:
		return maxi(0, (data as WandData).max_charges)
	return 0


## Adds charges clamped to [member WandData.max_charges] and returns how many
## were actually added. Charging a wand does not mark it used: a charged
## but never-zapped wand still hides its count in panel names.
func add_charges(amount: int) -> int:
	if amount <= 0:
		return 0
	var added: int = mini(amount, get_max_charges() - get_charges())
	if added <= 0:
		return 0
	charges = get_charges() + added
	charges_changed.emit()
	return added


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


## Wands are unique, charged objects: they never stack into one node.
func is_stackable() -> bool:
	return false
