class_name UpgradeTurretData
extends UpgradeItemData
## Upgrade item representing a placeable turret.
## Can be placed on an empty buildable platform cell, or equipped onto an existing turret
## to swap its body and projectile sprite while preserving all accumulated additive modifiers.

@export_group("Turret")
## Turret configuration placed on an empty buildable cell or swapped onto an existing turret.
@export var turret_data: TurretData


## Creates a deep runtime copy including nested TurretData, ProjectileData, and stacked modifiers.
func clone_item() -> UpgradeItemData:
	var copy: UpgradeTurretData = duplicate(false) as UpgradeTurretData
	if turret_data != null:
		var t_copy: TurretData = turret_data.duplicate(false) as TurretData
		t_copy.applied_upgrade_colors = turret_data.applied_upgrade_colors.duplicate()
		if turret_data.projectile_data != null:
			var p_copy: ProjectileData = turret_data.projectile_data.duplicate(false) as ProjectileData
			p_copy.extra_dots = turret_data.projectile_data.extra_dots.duplicate(true)
			t_copy.projectile_data = p_copy
		copy.turret_data = t_copy
	return copy


## Wraps an existing placed turret's TurretData into a carryable UpgradeTurretData.
static func from_turret_data(data: TurretData) -> UpgradeTurretData:
	var item: UpgradeTurretData = UpgradeTurretData.new()
	item.item_name = data.turret_name if data != null else "Turret"
	item.short_tag = "TUR"
	item.accent_color = Color(0.55, 0.85, 1.0, 1.0)
	item.turret_data = data
	return item
