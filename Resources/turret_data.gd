@tool
class_name TurretData
extends UpgradeItemData
## Data resource defining a placeable defense turret's identity, fire rate, range,
## visuals (base + top), and projectile configuration. Can be delivered as an upgrade item,
## placed on empty buildable cells, or equipped onto an existing turret to swap its visuals
## and projectile sprite while preserving accumulated additive modifiers.

@export_group("Combat")
## Seconds between shots (lower = faster fire rate).
@export_range(0.05, 10.0, 0.05) var fire_cooldown: float = 0.75
## Maximum targeting radius in pixels.
@export_range(48.0, 640.0, 8.0) var detection_range: float = 200.0
## Rotation speed of the turret top in radians per second.
@export_range(1.0, 40.0, 0.5) var rotation_speed: float = 14.0
## Number of projectiles fired per shot (1 = single shot, >1 = spread volley).
@export_range(1, 12, 1) var bullets_per_shot: int = 1
## Angular spread in degrees between adjacent projectiles in a multi-bullet volley.
@export_range(0.0, 45.0, 1.0) var spread_angle_degrees: float = 12.0
## Projectile definition fired by this turret.
@export var projectile_data: ProjectileData
## Optional custom projectile scene override (defaults to turret_projectile.tscn).
@export var projectile_scene: PackedScene

@export_group("Turret Visuals")
## Sprite sheet / animation visuals for the stationary turret base Sprite2D.
@export var base_visuals: SpriteVisualData
## Sprite sheet / animation visuals for the rotating turret top Sprite2D.
@export var top_visuals: SpriteVisualData

## Runtime visual pip colors for additive upgrades equipped on this turret.
var applied_upgrade_colors: Array[Color] = []


func _init() -> void:
	item_name = "Basic Turret"
	short_tag = "TUR"
	accent_color = Color(0.55, 0.85, 1.0, 1.0)


## Creates a deep runtime copy including nested ProjectileData and stacked modifiers.
func clone_item() -> UpgradeItemData:
	var copy: TurretData = super.clone_item() as TurretData
	copy.applied_upgrade_colors = applied_upgrade_colors.duplicate()
	if base_visuals != null:
		copy.base_visuals = base_visuals.clone()
	if top_visuals != null:
		copy.top_visuals = top_visuals.clone()
	if projectile_data != null:
		copy.projectile_data = projectile_data.clone_data()
	return copy
