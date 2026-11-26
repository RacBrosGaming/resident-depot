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
## Optional texture override for the projectile Sprite2D.
@export var texture: Texture2D
## Color tint applied to the projectile Sprite2D.
@export var tint: Color = Color.WHITE
## Number of horizontal frames in the projectile sprite sheet.
@export_range(1, 64, 1) var hframes: int = 1
## Number of vertical frames in the projectile sprite sheet.
@export_range(1, 64, 1) var vframes: int = 1
## Frame index to display (or starting frame when animate is enabled).
@export_range(0, 255, 1) var frame: int = 0
## When enabled, loops through all frames (hframes * vframes) at animation_fps.
@export var animate: bool = false
## Animation playback speed in frames per second when animate is enabled.
@export_range(0.0, 60.0, 0.5) var animation_fps: float = 12.0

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
