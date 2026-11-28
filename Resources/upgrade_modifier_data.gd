@tool
class_name UpgradeModifierData
extends UpgradeItemData
## Additive turret modifier equipped onto an already placed turret
## (faster bullets, fire rate, multishot, direct damage, splash AoE, and stacked DoTs).

@export_group("Combat Modifiers")
## Flat bonus added to projectile travel speed in pixels per second.
@export_range(0.0, 600.0, 10.0) var projectile_speed_bonus: float = 0.0
## Multiplier applied to turret fire_cooldown (< 1.0 fires faster, e.g. 0.85 = 15% faster).
@export_range(0.25, 1.0, 0.05) var fire_cooldown_multiplier: float = 1.0
## Additional bullets fired per volley (additive).
@export_range(0, 6, 1) var extra_bullets: int = 0
## Flat bonus damage added to each projectile.
@export_range(0, 25, 1) var bonus_damage: int = 0

@export_group("Splash AoE")
## Splash AoE radius (in pixels) added to each projectile on impact (additive).
@export_range(0.0, 256.0, 4.0) var splash_radius_bonus: float = 0.0
## Flat bonus splash damage added to each projectile (0 = matches direct hit damage).
@export_range(0, 50, 1) var splash_damage_bonus: int = 0

@export_group("Damage Over Time")
## Optional Damage-over-Time tag (e.g. "fire", "poison").
@export var dot_tag: String = ""
## Damage per DoT tick added to the turret's projectiles (0 = no DoT).
@export_range(0, 25, 1) var dot_damage_per_tick: int = 0
## Seconds between DoT ticks.
@export_range(0.1, 5.0, 0.05) var dot_tick_interval: float = 0.5
## Total DoT duration in seconds.
@export_range(0.0, 20.0, 0.25) var dot_duration: float = 0.0
