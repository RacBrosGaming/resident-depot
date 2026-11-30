@tool
class_name TowerLevelData
extends Resource
## Per-level perk configuration applied cumulatively at Lv2-Lv5 (stored in TowerData.level_upgrades).
## Automatic linear base damage & DoT scaling (N x base) applies on top of these perks.

@export_group("Combat Perks")
## Multiplier applied to fire_cooldown at this level (< 1.0 fires faster).
@export_range(0.25, 2.0, 0.05) var fire_cooldown_multiplier: float = 1.0
## Optional multiplier applied to linearly scaled damage (e.g. < 1.0 to balance extra_bullets).
@export_range(0.25, 3.0, 0.05) var damage_multiplier: float = 1.0
## Additional projectiles (or beam streams) unlocked at this level.
@export_range(0, 8, 1) var extra_bullets: int = 0
## Flat projectile travel speed bonus in pixels per second unlocked at this level.
@export_range(0.0, 600.0, 10.0) var projectile_speed_bonus: float = 0.0
## Additional unique zombies each flying projectile can pierce through.
@export_range(0, 64, 1) var pierce_bonus: int = 0

@export_group("Beam / Zap Perks")
## Additional beam length in local pixels unlocked at this level.
@export_range(0.0, 160.0, 4.0) var beam_length_bonus: float = 0.0
## Additional beam or zap width in local pixels unlocked at this level.
@export_range(0.0, 64.0, 2.0) var beam_width_bonus: float = 0.0

@export_group("Crowd Control Perks")
## Additional movement slow strength unlocked at this level (subtracts from slow_multiplier, min 0.15).
@export_range(0.0, 0.5, 0.05) var slow_strength_bonus: float = 0.0
## Additional knockback push distance in pixels unlocked at this level.
@export_range(0.0, 32.0, 0.5) var knockback_bonus: float = 0.0
## Additional stun duration in seconds unlocked at this level.
@export_range(0.0, 2.0, 0.05) var stun_duration_bonus: float = 0.0


## Accumulates cumulative perks from level_upgrades[0 .. target_level - 2] into one TowerLevelData.
static func accumulate(levels: Array[TowerLevelData], target_level: int) -> TowerLevelData:
	var combined := TowerLevelData.new()
	var perk_count: int = mini(maxi(0, target_level - 1), levels.size())
	for i: int in range(perk_count):
		var perk: TowerLevelData = levels[i]
		if perk == null:
			continue
		combined.fire_cooldown_multiplier *= perk.fire_cooldown_multiplier
		combined.damage_multiplier *= perk.damage_multiplier
		combined.extra_bullets += perk.extra_bullets
		combined.projectile_speed_bonus += perk.projectile_speed_bonus
		combined.pierce_bonus += perk.pierce_bonus
		combined.beam_length_bonus += perk.beam_length_bonus
		combined.beam_width_bonus += perk.beam_width_bonus
		combined.slow_strength_bonus += perk.slow_strength_bonus
		combined.knockback_bonus += perk.knockback_bonus
		combined.stun_duration_bonus += perk.stun_duration_bonus
	return combined
