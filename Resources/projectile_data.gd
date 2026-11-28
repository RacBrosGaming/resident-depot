@tool
class_name ProjectileData
extends Resource
## Data resource defining a turret projectile's damage, speed, visuals, and special effects
## (such as splash damage or damage over time). Swappable for turret upgrades.

@export_group("Core")
## Direct hit damage dealt to the struck zombie.
@export_range(1, 100, 1) var damage: int = 1
## Travel speed in pixels per second.
@export_range(40.0, 1200.0, 10.0) var speed: float = 190.0
## Maximum lifetime in seconds before the projectile despawns automatically.
@export_range(0.2, 10.0, 0.1) var max_lifetime: float = 2.5

@export_group("Visuals")
## Optional sprite sheet / animation visuals for the projectile Sprite2D.
@export var visuals: SpriteVisualData

@export_group("Splash Damage")
## Area-of-effect radius in pixels on impact (0 = single-target only).
@export_range(0.0, 256.0, 4.0) var splash_radius: float = 0.0
## Damage dealt to nearby zombies within splash_radius (0 = matches direct damage).
@export_range(0, 100, 1) var splash_damage: int = 0

@export_group("Damage Over Time")
## Damage applied per DoT tick (0 = no damage over time).
@export_range(0, 50, 1) var dot_damage_per_tick: int = 0
## Seconds between each DoT tick.
@export_range(0.1, 5.0, 0.05) var dot_tick_interval: float = 0.5
## Total duration of the DoT effect in seconds (0 = disabled).
@export_range(0.0, 30.0, 0.25) var dot_duration: float = 0.0
## Additional stacked DoT effects added by turret upgrades (each dict: damage, interval, duration, tag).
var extra_dots: Array[Dictionary] = []


## Returns a deep runtime copy including nested SpriteVisualData and stacked DoTs.
func clone_data() -> ProjectileData:
	var copy: ProjectileData = duplicate(false) as ProjectileData
	copy.extra_dots = extra_dots.duplicate(true)
	if visuals != null:
		copy.visuals = visuals.clone()
	return copy
