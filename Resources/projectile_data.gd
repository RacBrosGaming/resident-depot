@tool
class_name ProjectileData
extends Resource
## Data resource defining a turret attack's delivery mode (flying projectile or continuous muzzle beam),
## damage, speed/dimensions, visuals, and special effects (splash AoE and stacked DoTs).
## Shared across both TurretProjectile and TurretBeam so upgrades apply uniformly.

enum DeliveryMode {
	PROJECTILE,
	BEAM,
	ZAP,
}

const MIN_BEAM_LENGTH: float = 16.0
const MIN_ZAP_LENGTH: float = 8.0
const MAX_BEAM_LENGTH: float = 320.0
const MIN_BEAM_WIDTH: float = 4.0
const MAX_BEAM_WIDTH: float = 96.0
const MAX_PROJECTILE_SPEED: float = 1200.0
const MAX_PIERCE_COUNT: int = 64
const MAX_SPLASH_RADIUS: float = 256.0
const MIN_SLOW_MULTIPLIER: float = 0.15
const MAX_KNOCKBACK_DISTANCE: float = 64.0
const MAX_STUN_DURATION: float = 5.0

@export_group("Core")
## Whether this attack spawns detached flying projectiles, a continuous muzzle beam, or brief multi-target zap arcs.
@export var delivery_mode: DeliveryMode = DeliveryMode.PROJECTILE
## Direct hit damage dealt to each struck zombie (per bullet impact, beam tick, or zap burst).
@export_range(0, 100, 1) var damage: int = 1
## Travel speed in pixels per second (for PROJECTILE mode).
@export_range(40.0, 1200.0, 10.0) var speed: float = 190.0
## Maximum lifetime in seconds before a flying projectile or zap visual despawns automatically.
@export_range(0.05, 10.0, 0.05) var max_lifetime: float = 2.5
## Maximum number of unique zombies a flying projectile can hit before despawning (1 = stops on first hit).
@export_range(1, 64, 1) var pierce_count: int = 1

@export_group("Beam")
## Base length of the beam/zap in local pixels when delivery_mode is BEAM or ZAP.
@export_range(16.0, 480.0, 4.0) var beam_length: float = 72.0
## Base width (hitbox & visual height) of the beam/zap in local pixels when delivery_mode is BEAM or ZAP.
@export_range(4.0, 96.0, 2.0) var beam_width: float = 20.0
## Frame index where the looping portion of an animated beam starts (frames before this play once on ignite).
@export_range(0, 64, 1) var beam_loop_start_frame: int = 0

@export_group("Zap")
## Minimum seconds a ZAP turret charges up before firing when targets enter range (0 = no mandatory windup).
@export_range(0.0, 2.0, 0.05) var zap_min_charge_time: float = 0.25
## Maximum seconds a ZAP turret holds its burst while waiting for nearby zombies to enter range (0 = fire immediately).
@export_range(0.0, 2.0, 0.05) var zap_max_hold_delay: float = 0.4
## Extra radius in pixels beyond detection_range scanned for approaching zombies during ZAP hold.
@export_range(0.0, 128.0, 4.0) var zap_sense_margin: float = 24.0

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

@export_group("Crowd Control")
## Distance in pixels to push struck zombies backward along their path (0 = no knockback).
@export_range(0.0, 64.0, 1.0) var knockback_distance: float = 0.0
## Movement speed multiplier applied on hit when slow_duration > 0 (e.g. 0.55 = 45% slow).
@export_range(0.1, 1.0, 0.05) var slow_multiplier: float = 1.0
## Duration in seconds of the movement slow applied on hit (0 = disabled).
@export_range(0.0, 15.0, 0.1) var slow_duration: float = 0.0
## Duration in seconds of a full movement stun applied on hit (0 = disabled).
@export_range(0.0, 5.0, 0.05) var stun_duration: float = 0.0

## Runtime display name of the turret that owns this projectile (populated by TurretData.clone_item).
var source_name: String = ""


## Returns a deep runtime copy including nested SpriteVisualData.
func clone_data() -> ProjectileData:
	var copy: ProjectileData = duplicate(false) as ProjectileData
	copy.source_name = source_name
	if visuals != null:
		copy.visuals = visuals.clone()
	return copy


## Returns beam_length clamped to valid bounds for this delivery mode.
func get_clamped_length() -> float:
	var min_len: float = MIN_ZAP_LENGTH if delivery_mode == DeliveryMode.ZAP else MIN_BEAM_LENGTH
	return clampf(beam_length, min_len, MAX_BEAM_LENGTH)


## Returns beam_width clamped to valid bounds.
func get_clamped_width() -> float:
	return clampf(beam_width, MIN_BEAM_WIDTH, MAX_BEAM_WIDTH)


## Scales this runtime copy's combat stats for a turret level and accumulated TurretLevelData perks.
func apply_level_scaling(
	target_level: int,
	damage_mult: float,
	speed_bonus: float,
	pierce_bonus: int,
	splash_radius_bonus: float,
	splash_damage_bonus: int,
	beam_length_bonus: float,
	beam_width_bonus: float,
	slow_strength_bonus: float = 0.0,
	knockback_bonus: float = 0.0,
	stun_duration_bonus: float = 0.0
) -> void:
	if damage > 0:
		damage = maxi(1, roundi(float(damage * target_level) * damage_mult))
	if dot_damage_per_tick > 0:
		dot_damage_per_tick = maxi(1, roundi(float(dot_damage_per_tick * target_level) * damage_mult))
	speed = minf(MAX_PROJECTILE_SPEED, speed + speed_bonus)
	pierce_count = clampi(pierce_count + pierce_bonus, 1, MAX_PIERCE_COUNT)
	splash_radius = minf(MAX_SPLASH_RADIUS, splash_radius + splash_radius_bonus)
	if splash_damage_bonus > 0:
		splash_damage += splash_damage_bonus
	beam_length = clampf(beam_length + beam_length_bonus, MIN_BEAM_LENGTH, MAX_BEAM_LENGTH)
	beam_width = clampf(beam_width + beam_width_bonus, MIN_BEAM_WIDTH, MAX_BEAM_WIDTH)
	if slow_duration > 0.0 and slow_strength_bonus > 0.0:
		slow_multiplier = maxf(MIN_SLOW_MULTIPLIER, slow_multiplier - slow_strength_bonus)
	if knockback_bonus > 0.0:
		knockback_distance = minf(MAX_KNOCKBACK_DISTANCE, knockback_distance + knockback_bonus)
	if stun_duration_bonus > 0.0:
		stun_duration = minf(MAX_STUN_DURATION, stun_duration + stun_duration_bonus)


## Applies direct damage, status effects (DoT, slow, stun, knockback), and optional splash AoE to a struck zombie.
## Shared by TurretProjectile, TurretBeam, and TurretZap so all upgrades work identically across delivery modes.
func apply_hit_to_zombie(primary_target: Zombie, hit_pos: Vector2, tree: SceneTree) -> void:
	if primary_target == null or not is_instance_valid(primary_target):
		return

	apply_crowd_control_to_zombie(primary_target)
	if damage > 0:
		primary_target.take_damage(damage, source_name)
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
			apply_crowd_control_to_zombie(nearby)
			if splash_dmg > 0:
				nearby.take_damage(splash_dmg, source_name)
			apply_dots_to_zombie(nearby)


## Applies this ProjectileData's built-in DoT to target if configured.
func apply_dots_to_zombie(target: Zombie) -> void:
	if target == null or not is_instance_valid(target):
		return
	if dot_damage_per_tick > 0 and dot_duration > 0.0:
		var vis_tint: Color = visuals.tint if visuals != null else Color.WHITE
		var base_color: Color = vis_tint if vis_tint != Color.WHITE else Color(1.0, 0.45, 0.2, 1.0)
		target.apply_dot(dot_damage_per_tick, dot_tick_interval, dot_duration, base_color, source_name)


## Applies knockback, slow, and stun crowd-control effects to target if configured.
func apply_crowd_control_to_zombie(target: Zombie) -> void:
	if target == null or not is_instance_valid(target):
		return
	if knockback_distance > 0.0:
		target.apply_knockback(knockback_distance)
	if slow_duration > 0.0 and slow_multiplier < 1.0:
		target.apply_slow(slow_multiplier, slow_duration, Color(0.35, 0.78, 1.0, 1.0))
	if stun_duration > 0.0:
		target.apply_stun(stun_duration, Color(0.45, 0.95, 1.0, 1.0))
