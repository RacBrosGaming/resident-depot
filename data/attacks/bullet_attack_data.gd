@tool
class_name BulletAttackData
extends AttackData
## Flying projectile attack payload (Nailgun, Sawblade) spawned as TowerProjectile.

const MAX_PROJECTILE_SPEED: float = 1200.0
const MAX_PIERCE_COUNT: int = 64

@export_group("Projectile")
## Travel speed in pixels per second.
@export_range(40.0, 1200.0, 10.0) var speed: float = 190.0
## Maximum lifetime in seconds before despawning automatically.
@export_range(0.05, 10.0, 0.05) var max_lifetime: float = 2.5
## Maximum number of unique zombies this projectile can pierce before despawning.
@export_range(1, 64, 1) var pierce_count: int = 1


func apply_level_scaling(target_level: int, perks: TowerLevelData) -> void:
	super.apply_level_scaling(target_level, perks)
	if perks == null:
		return
	speed = minf(MAX_PROJECTILE_SPEED, speed + perks.projectile_speed_bonus)
	pierce_count = clampi(pierce_count + perks.pierce_bonus, 1, MAX_PIERCE_COUNT)
