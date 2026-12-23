class_name SelfActions
extends RefCounted

## Actions offered by the self Action panel (right-clicking the active
## entity, or the [code]action_menu[/code] key): things the entity does
## to itself or uses where it stands.
##
## Choices are listed by what applies to [param entity] in [param
## context], not by whether it can currently succeed, so context-gated
## rows (stairs, pad) appear exactly when usable. Rows use the same
## shape as the other Action panels; the panel appends its own Cancel
## row. A row may be dimmed with a "refusal" text: activating it shows
## the refusal and keeps the panel open (see Universe._resolve_confirmation).
##
## Future choices, each waiting on a property or mechanic that does not
## exist yet: Teleport, Polymorph, Search.

## [param context] carries what the entity stands on: "stairs" (Stairs
## or null) and "pad" (usable TeleportPad or null).
static func get_choices(entity: Entity,
		context: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not is_instance_valid(entity):
		return result
	result.append({"text": "Wait", "meta": &"wait", "dim": false})
	# Stairs win over a pad when both share the tile, mirroring
	# Universe._open_underfoot_confirmation.
	var stairs: Stairs = context.get("stairs") as Stairs
	var pad: TeleportPad = context.get("pad") as TeleportPad
	if is_instance_valid(stairs):
		result.append({
			"text": "Use stairs", "meta": &"use_stairs", "dim": false})
	elif is_instance_valid(pad):
		result.append({
			"text": "Use teleport pad",
			"meta": &"use_teleport_pad",
			"dim": false,
		})
	# Jump appears only with the jumping property; when the entity
	# momentarily cannot jump the row is dimmed with the refusal reason.
	if entity.has_property_id(&"jumping"):
		var jump_row: Dictionary = {
			"text": "Jump", "meta": &"jump", "dim": not entity.can_jump()}
		if bool(jump_row["dim"]):
			jump_row["refusal"] = entity.get_jump_refusal()
		result.append(jump_row)
	if entity.get_melee_reach() > 1:
		result.append({"text": "Strike", "meta": &"strike", "dim": false})
	return result
