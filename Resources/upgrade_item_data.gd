@tool
class_name UpgradeItemData
extends Resource
## Base data resource for any deliverable/carryable upgrade item.
## Subclassed into TurretData, UpgradeTrapData, and UpgradePlayerData
## so each upgrade resource only exposes the Inspector fields relevant to its type.

@export_group("Identity")
## Human-readable name of this upgrade.
@export var item_name: String = "Upgrade"
## Short 2-4 character label drawn on delivery boxes, puzzle spots, and carried-item badges.
@export var short_tag: String = "UPG"
## Rarity/power tier of this upgrade (0 = junk/dud, 1 = basic, 5 = strongest). Controlled by PuzzleLevel tier spawn percentages.
@export_range(0, 5, 1) var tier: int = 1
## Whether this item can be collected/picked up by the player (false for Tier 0 broken junk crates).
@export var can_pickup: bool = true

@export_group("Visuals")
## Accent color used for delivery boxes, puzzle badges, carried indicators, and turret upgrade pips.
@export var accent_color: Color = Color(0.85, 0.9, 1.0, 1.0)
## Grid footprint in cells (width x height). Use (1, 1) for standard 24x24 items and (2, 2) for 48x48 large turrets/crates.
@export var footprint_size: Vector2i = Vector2i.ONE:
	set(value):
		footprint_size = Vector2i(maxi(1, value.x), maxi(1, value.y))
		emit_changed()
## Optional custom sprite sheet / animation shown on the ground in DeliveryPickup and PuzzleGrid.
@export var ground_visuals: SpriteVisualData = preload("res://Resources/Upgrades/default_box.tres")


## Returns the clamped grid footprint in cells (minimum 1x1).
func get_footprint_size() -> Vector2i:
	return Vector2i(maxi(1, footprint_size.x), maxi(1, footprint_size.y))


## Creates a runtime copy of this upgrade item (overridden by subclasses with nested resources).
func clone_item() -> UpgradeItemData:
	var copy: UpgradeItemData = duplicate(false) as UpgradeItemData
	if ground_visuals != null:
		copy.ground_visuals = ground_visuals.clone()
	return copy
