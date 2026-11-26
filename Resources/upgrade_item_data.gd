class_name UpgradeItemData
extends Resource
## Base data resource for any deliverable/carryable upgrade item.
## Subclassed into UpgradeTurretData, UpgradeModifierData, UpgradeTrapData, and UpgradePlayerData
## so each upgrade resource only exposes the Inspector fields relevant to its type.

@export_group("Identity")
## Human-readable name of this upgrade.
@export var item_name: String = "Upgrade"
## Short 2-4 character label drawn on delivery boxes, puzzle spots, and carried-item badges.
@export var short_tag: String = "UPG"
## Rarity/power tier of this upgrade (1 = basic, 5 = strongest). Controlled by PuzzleLevel tier spawn percentages.
@export_range(1, 5, 1) var tier: int = 1

@export_group("Visuals")
## Accent color used for delivery boxes, puzzle badges, carried indicators, and turret upgrade pips.
@export var accent_color: Color = Color(0.85, 0.9, 1.0, 1.0)
## Optional custom sprite texture shown on the ground when this upgrade is staged in DeliveryPickup.
@export var ground_texture: Texture2D


## Creates a runtime copy of this upgrade item (overridden by subclasses with nested resources).
func clone_item() -> UpgradeItemData:
	return duplicate(false) as UpgradeItemData
