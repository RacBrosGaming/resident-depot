class_name UpgradeItemData
extends Resource
## Base data resource for any deliverable/carryable upgrade item.
## Subclassed into TurretData, UpgradeModifierData, UpgradeTrapData, and UpgradePlayerData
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

@export_subgroup("Ground Sprite")
## Optional custom sprite texture shown on the ground when this upgrade is staged in DeliveryPickup.
@export var ground_texture: Texture2D
## Number of horizontal frames in the ground sprite sheet.
@export_range(1, 64, 1) var ground_hframes: int = 1
## Number of vertical frames in the ground sprite sheet.
@export_range(1, 64, 1) var ground_vframes: int = 1
## Frame index to display (or starting frame when ground_animate is enabled).
@export_range(0, 255, 1) var ground_frame: int = 0
## When enabled, loops through all ground frames (ground_hframes * ground_vframes) at ground_animation_fps.
@export var ground_animate: bool = false
## Playback speed in frames per second when ground_animate is enabled.
@export_range(0.0, 60.0, 0.5) var ground_animation_fps: float = 12.0


## Creates a runtime copy of this upgrade item (overridden by subclasses with nested resources).
func clone_item() -> UpgradeItemData:
	return duplicate(false) as UpgradeItemData
