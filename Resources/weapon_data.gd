class_name WeaponData
extends Resource
## Data resource defining a player-held weapon's fire rate, auto-targeting range,
## visuals, and projectile configuration (reuses ProjectileData from the turret system).

@export_group("Identity")
## Display name for future inventory and upgrade UI.
@export var weapon_name: String = "Sidearm"

@export_group("Combat")
## Seconds between shots.
@export_range(0.05, 5.0, 0.05) var fire_cooldown: float = 0.4
## Maximum auto-targeting radius in pixels.
@export_range(48.0, 640.0, 8.0) var detection_range: float = 220.0
## Projectile definition fired by this weapon.
@export var projectile_data: ProjectileData
## Optional custom projectile scene override (defaults to turret_projectile.tscn).
@export var projectile_scene: PackedScene

@export_group("Visuals")
## Texture for the held weapon Sprite2D.
@export var texture: Texture2D
## Optional tint for the weapon Sprite2D.
@export var tint: Color = Color.WHITE
