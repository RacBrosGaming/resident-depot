@tool
class_name UpgradeItemData
extends Resource
## Base data resource for any deliverable/carryable upgrade item.
## Subclassed into TowerData, UpgradeTrapData, and UpgradeConsumableData so each
## resource only exposes Inspector fields relevant to its type.

@export_group("Identity")
## Human-readable name of this upgrade.
@export var item_name: String = "Upgrade"
## Short 2-4 character label drawn on delivery crates, puzzle spots, and carried-item badges.
@export var short_tag: String = "UPG"
## Rarity/power tier of this upgrade (0 = unpickable junk, 1 = basic, 5 = strongest).
@export_range(0, 5, 1) var tier: int = 1
## Whether this item can be collected/picked up by the player (false for Tier 0 broken junk crates).
@export var can_pickup: bool = true

@export_group("Visuals")
## Accent color used for crate tag borders, focus highlights, and tower level pips.
@export var accent_color: Color = Color(0.85, 0.9, 1.0, 1.0)
## Grid footprint in cells (1x1 for standard 24x24 items, 2x2 for 48x48 large crates/towers).
@export var footprint_size: Vector2i = Vector2i.ONE:
	set(value):
		footprint_size = Vector2i(maxi(1, value.x), maxi(1, value.y))
		emit_changed()
## Static texture or AtlasTexture shown on the ground in UpgradePickup.
@export var ground_texture: Texture2D:
	set(value):
		ground_texture = value
		emit_changed()
## Optional pool of textures/AtlasTextures picked randomly at runtime (e.g. broken junk crates).
@export var ground_texture_variants: Array[Texture2D] = []


## Returns the clamped grid footprint in cells (minimum 1x1).
func get_footprint_size() -> Vector2i:
	return Vector2i(maxi(1, footprint_size.x), maxi(1, footprint_size.y))


## Returns the active ground texture (choosing a random variant if configured).
func resolve_ground_texture() -> Texture2D:
	if not Engine.is_editor_hint() and not ground_texture_variants.is_empty():
		var chosen: Texture2D = ground_texture_variants[randi() % ground_texture_variants.size()]
		if chosen != null:
			return chosen
	if ground_texture != null:
		return ground_texture
	if not ground_texture_variants.is_empty():
		return ground_texture_variants[0]
	return null


## Creates a runtime copy of this upgrade item, locking in any random ground texture variant.
func clone_item() -> UpgradeItemData:
	var copy: UpgradeItemData = duplicate(false) as UpgradeItemData
	if not Engine.is_editor_hint() and not ground_texture_variants.is_empty():
		copy.ground_texture = resolve_ground_texture()
		copy.ground_texture_variants = []
	return copy
