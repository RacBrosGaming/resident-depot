class_name TurretData
extends Resource
## Data resource defining a defense turret's fire rate, range, visuals (base + top),
## and projectile configuration. Can be swapped or upgraded at runtime.

@export_group("Identity")
## Display name for future inventory and upgrade UI.
@export var turret_name: String = "Basic Turret"

@export_group("Combat")
## Seconds between shots (lower = faster fire rate).
@export_range(0.05, 10.0, 0.05) var fire_cooldown: float = 0.75
## Maximum targeting radius in pixels.
@export_range(48.0, 640.0, 8.0) var detection_range: float = 200.0
## Rotation speed of the turret top in radians per second.
@export_range(1.0, 40.0, 0.5) var rotation_speed: float = 14.0
## Projectile definition fired by this turret.
@export var projectile_data: ProjectileData
## Optional custom projectile scene override (defaults to turret_projectile.tscn).
@export var projectile_scene: PackedScene

@export_group("Visuals")
## Texture for the stationary turret base Sprite2D.
@export var base_texture: Texture2D
## Texture for the rotating turret top Sprite2D.
@export var top_texture: Texture2D
## Optional tint for the turret base Sprite2D.
@export var base_tint: Color = Color.WHITE
## Optional tint for the turret top Sprite2D.
@export var top_tint: Color = Color.WHITE
