class_name Ranged
extends RefCounted


static func get_loadout(entity: Entity) -> Dictionary:
	var result: Dictionary = {
		"launcher": null,
		"projectile": null,
		"thrown": false,
	}
	if not is_instance_valid(entity) or entity.tile_size != 1:
		return result
	if not (entity.data is EntityData):
		return result
	var race: RaceData = (entity.data as EntityData).race
	if not race:
		return result
	var body: BodyData = entity.get_body()
	if not body:
		return result
	for part: AnatomyData in body.anatomy:
		for equipped: Item in entity.get_equipped_items_in_slot(part):
			if not equipped.data is WeaponData:
				continue
			var equipped_weapon: WeaponData = equipped.data as WeaponData
			if not equipped_weapon.projectiles.is_empty():
				var ammo: Item = _equipped_ammo(entity, body, equipped_weapon)
				if ammo:
					result.launcher = equipped
					result.projectile = ammo
					result.thrown = false
					return result
	for part: AnatomyData in body.anatomy:
		for equipped: Item in entity.get_equipped_items_in_slot(part):
			if not equipped.data is WeaponData:
				continue
			var equipped_weapon: WeaponData = equipped.data as WeaponData
			if equipped_weapon.ranged and not equipped_weapon.requires_weapon:
				result.launcher = null
				result.projectile = equipped
				result.thrown = true
				return result
	return result


static func can_use(entity: Entity) -> bool:
	if not is_instance_valid(entity) or entity.tile_size != 1:
		return false
	var loadout: Dictionary = get_loadout(entity)
	return is_instance_valid(loadout.get("projectile"))


static func build_profile(entity: Entity, loadout: Dictionary) -> AttackProfile:
	var profile: AttackProfile = AttackProfile.new()
	if not is_instance_valid(entity):
		return profile
	var projectile: Item = loadout.get("projectile") as Item
	if not is_instance_valid(projectile) or not projectile.data is WeaponData:
		return profile
	var projectile_weapon: WeaponData = projectile.data as WeaponData
	var launcher: Item = loadout.get("launcher") as Item
	var launcher_weapon: WeaponData = (
			launcher.data as WeaponData if is_instance_valid(launcher)
			and launcher.data is WeaponData else null)
	profile.weapon = projectile
	profile.skill = projectile_weapon.category
	profile.ability = &"DEX"
	profile.is_ranged = true
	profile.grants_skill = true
	profile.damage_dice = projectile_weapon.damage_dice
	profile.damage_sides = projectile_weapon.damage_sides
	profile.attack_bonus = projectile_weapon.attack_bonus
	profile.damage_bonus = (
			projectile_weapon.damage_bonus + projectile.enchantment_level)
	if launcher_weapon:
		profile.attack_bonus += launcher_weapon.attack_bonus
		profile.damage_bonus += (
				launcher_weapon.damage_bonus + launcher.enchantment_level)
	return profile


static func _is_compatible_ammo(item: Item, launcher: WeaponData) -> bool:
	if not is_instance_valid(item) or not item.data is WeaponData:
		return false
	var ammo_data: WeaponData = item.data as WeaponData
	return launcher.projectiles.has(ammo_data)


static func _equipped_ammo(
		entity: Entity, body: BodyData, launcher: WeaponData) -> Item:
	var selected: Item = entity.current_inventory_item
	if is_instance_valid(selected) and _is_compatible_ammo(selected, launcher):
		for part: AnatomyData in body.anatomy:
			if (part.holds_projectiles
					and entity.get_equipped_items_in_slot(part).has(selected)):
				return selected
	for part: AnatomyData in body.anatomy:
		if not part.holds_projectiles:
			continue
		for item: Item in entity.get_equipped_items_in_slot(part):
			if _is_compatible_ammo(item, launcher):
				return item
	return null
