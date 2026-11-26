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
@export_subgroup("Base Sprite")
## Texture for the stationary turret base Sprite2D.
@export var base_texture: Texture2D
## Optional tint for the turret base Sprite2D.
@export var base_tint: Color = Color.WHITE
## Number of horizontal frames in the base sprite sheet.
@export_range(1, 64, 1) var base_hframes: int = 1
## Number of vertical frames in the base sprite sheet.
@export_range(1, 64, 1) var base_vframes: int = 1
## Frame index to display (or starting frame when base_animate is enabled).
@export_range(0, 255, 1) var base_frame: int = 0
## When enabled, loops through all base frames (base_hframes * base_vframes) at base_animation_fps.
@export var base_animate: bool = false
## Playback speed in frames per second when base_animate is enabled.
@export_range(0.0, 60.0, 0.5) var base_animation_fps: float = 12.0

@export_subgroup("Top Sprite")
## Texture for the rotating turret top Sprite2D.
@export var top_texture: Texture2D
## Optional tint for the turret top Sprite2D.
@export var top_tint: Color = Color.WHITE
## Number of horizontal frames in the top sprite sheet.
@export_range(1, 64, 1) var top_hframes: int = 1
## Number of vertical frames in the top sprite sheet.
@export_range(1, 64, 1) var top_vframes: int = 1
## Frame index to display (or starting frame when top_animate is enabled).
@export_range(0, 255, 1) var top_frame: int = 0
## When enabled, loops through all top frames (top_hframes * top_vframes) at top_animation_fps.
@export var top_animate: bool = false
## Playback speed in frames per second when top_animate is enabled.
@export_range(0.0, 60.0, 0.5) var top_animation_fps: float = 12.0

## Runtime visual pip colors for additive upgrades equipped on this turret.
var applied_upgrade_colors: Array[Color] = []


func _init() -> void:
	item_name = "Basic Turret"
	short_tag = "TUR"
	accent_color = Color(0.55, 0.85, 1.0, 1.0)


## Creates a deep runtime copy including nested ProjectileData and stacked modifiers.
func clone_item() -> UpgradeItemData:
	var copy: TurretData = duplicate(false) as TurretData
	copy.applied_upgrade_colors = applied_upgrade_colors.duplicate()
	if projectile_data != null:
		var p_copy: ProjectileData = projectile_data.duplicate(false) as ProjectileData
		p_copy.extra_dots = projectile_data.extra_dots.duplicate(true)
		copy.projectile_data = p_copy
	return copy
