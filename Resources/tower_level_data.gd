@tool
class_name TurretLevelData
extends Resource
## Per-level perk configuration applied when a Turret reaches a given level (Lv2-Lv5).
## Stored in TurretData.level_upgrades (index 0 = Lv2, index 1 = Lv3, index 2 = Lv4, index 3 = Lv5).
## Perks stack cumulatively as the turret levels up, on top of automatic linear base damage scaling.

@export_group("Combat Perks")
## Multiplier applied to fire_cooldown at this level (< 1.0 fires faster).
@export_range(0.25, 2.0, 0.05) var fire_cooldown_multiplier: float = 1.0
## Optional multiplier applied to linearly scaled damage at this level (e.g. < 1.0 to balance extra_bullets).
@export_range(0.25, 3.0, 0.05) var damage_multiplier: float = 1.0
## Additional projectiles fired per volley unlocked at this level.
@export_range(0, 8, 1) var extra_bullets: int = 0
## Flat projectile travel speed bonus in pixels per second unlocked at this level.
@export_range(0.0, 600.0, 10.0) var projectile_speed_bonus: float = 0.0
## Additional unique zombies each flying projectile can pierce through unlocked at this level.
@export_range(0, 64, 1) var pierce_bonus: int = 0

@export_group("Splash AoE")
## Additional AoE splash radius in pixels unlocked at this level (0 = no change).
@export_range(0.0, 160.0, 4.0) var splash_radius_bonus: float = 0.0
## Additional AoE splash damage unlocked at this level (0 = matches direct damage when splash_radius > 0).
@export_range(0, 50, 1) var splash_damage_bonus: int = 0

@export_group("Beam Perks")
## Additional beam length in local pixels unlocked at this level (for BEAM delivery mode).
@export_range(0.0, 160.0, 4.0) var beam_length_bonus: float = 0.0
## Additional beam width in local pixels unlocked at this level (for BEAM delivery mode).
@export_range(0.0, 64.0, 2.0) var beam_width_bonus: float = 0.0

@export_group("Crowd Control Perks")
## Additional movement slow strength unlocked at this level (subtracts from slow_multiplier, min 0.15).
@export_range(0.0, 0.5, 0.05) var slow_strength_bonus: float = 0.0
## Additional knockback push distance in pixels unlocked at this level.
@export_range(0.0, 32.0, 0.5) var knockback_bonus: float = 0.0
## Additional stun duration in seconds unlocked at this level.
@export_range(0.0, 2.0, 0.05) var stun_duration_bonus: float = 0.0


## Creates a copy of this level perk entry.
func clone_level_data() -> TurretLevelData:
	return duplicate(false) as TurretLevelData
