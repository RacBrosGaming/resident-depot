@tool
class_name ProjectileData
extends Resource
## Data resource defining a turret attack's delivery mode (flying projectile or continuous muzzle beam),
## damage, speed/dimensions, visuals, and special effects (splash AoE and stacked DoTs).
## Shared across both TurretProjectile and TurretBeam so upgrades apply uniformly.

enum DeliveryMode {
	PROJECTILE,
	BEAM,
}

@export_group("Core")
## Whether this attack spawns detached flying projectiles or activates a continuous muzzle-attached beam.
@export var delivery_mode: DeliveryMode = DeliveryMode.PROJECTILE
## Direct hit damage dealt to each struck zombie (per bullet impact or per beam tick).
@export_range(1, 100, 1) var damage: int = 1
## Travel speed in pixels per second (for PROJECTILE mode; speed upgrades also extend BEAM reach).
@export_range(40.0, 1200.0, 10.0) var speed: float = 190.0
## Maximum lifetime in seconds before a flying projectile despawns automatically.
@export_range(0.2, 10.0, 0.1) var max_lifetime: float = 2.5

@export_group("Beam")
## Base length of the beam in local pixels when delivery_mode is BEAM.
@export_range(16.0, 480.0, 4.0) var beam_length: float = 72.0
## Base width (hitbox & visual height) of the beam in local pixels when delivery_mode is BEAM.
@export_range(4.0, 96.0, 2.0) var beam_width: float = 20.0
## Frame index where the looping portion of an animated beam starts (frames before this play once on ignite).
@export_range(0, 64, 1) var beam_loop_start_frame: int = 0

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


## Returns a deep runtime copy including nested SpriteVisualData.
func clone_data() -> ProjectileData:
	var copy: ProjectileData = duplicate(false) as ProjectileData
	if visuals != null:
		copy.visuals = visuals.clone()
	return copy


## Applies direct damage, base/stacked DoTs, and optional splash AoE to a struck zombie.
## Shared by TurretProjectile and TurretBeam so all upgrades work identically across delivery modes.
func apply_hit_to_zombie(primary_target: Zombie, hit_pos: Vector2, tree: SceneTree) -> void:
	if primary_target == null or not is_instance_valid(primary_target):
		return

	primary_target.take_damage(damage)
	apply_dots_to_zombie(primary_target)

	if splash_radius <= 0.0 or tree == null:
		return

	var splash_dmg: int = splash_damage if splash_damage > 0 else damage
	var radius_sq: float = splash_radius * splash_radius
	for node: Node in tree.get_nodes_in_group(&"zombies"):
		var nearby: Zombie = node as Zombie
		if nearby == null or nearby == primary_target or not is_instance_valid(nearby):
			continue
		if hit_pos.distance_squared_to(nearby.get_target_position()) <= radius_sq:
			nearby.take_damage(splash_dmg)
			apply_dots_to_zombie(nearby)


## Applies this ProjectileData's built-in DoT to target if configured.
func apply_dots_to_zombie(target: Zombie) -> void:
	if target == null or not is_instance_valid(target):
		return
	if dot_damage_per_tick > 0 and dot_duration > 0.0:
		var vis_tint: Color = visuals.tint if visuals != null else Color.WHITE
		var base_color: Color = vis_tint if vis_tint != Color.WHITE else Color(1.0, 0.45, 0.2, 1.0)
		target.apply_dot(dot_damage_per_tick, dot_tick_interval, dot_duration, base_color)
