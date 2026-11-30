@tool
class_name AttackData
extends Resource
## Base combat payload resource for tower attacks.
## Subclassed into BulletAttackData, BeamAttackData, and ZapAttackData so each .tres
## only exposes Inspector properties relevant to its delivery mode.

const MIN_SLOW_MULTIPLIER: float = 0.15
const MAX_KNOCKBACK_DISTANCE: float = 64.0
const MAX_STUN_DURATION: float = 5.0

@export_group("Core")
## Direct hit damage dealt to each struck zombie (0 for pure CC towers like Vacuum).
@export_range(0, 100, 1) var damage: int = 1

@export_group("Visuals")
## Optional native SpriteFrames animation for animated projectiles, beams, or zaps.
@export var sprite_frames: SpriteFrames
## Optional static Texture2D fallback when sprite_frames is unset (e.g. Nail).
@export var texture: Texture2D
## Color tint applied to the attack visual.
@export var tint: Color = Color.WHITE

@export_group("Damage Over Time")
## Damage applied per DoT tick (0 = no damage over time).
@export_range(0, 50, 1) var dot_damage_per_tick: int = 0
## Seconds between each DoT tick.
@export_range(0.1, 5.0, 0.05) var dot_tick_interval: float = 0.5
## Total duration of the DoT effect in seconds (0 = disabled).
@export_range(0.0, 30.0, 0.25) var dot_duration: float = 0.0
## Tint applied to zombies burning/afflicted by this DoT.
@export var dot_tint: Color = Color(1.0, 0.45, 0.2, 1.0)

@export_group("Crowd Control")
## Distance in pixels to push struck zombies backward along their path (0 = no knockback).
@export_range(0.0, 64.0, 1.0) var knockback_distance: float = 0.0
## Movement speed multiplier applied on hit when slow_duration > 0 (e.g. 0.55 = 45% slow).
@export_range(0.1, 1.0, 0.05) var slow_multiplier: float = 1.0
## Duration in seconds of the movement slow applied on hit (0 = disabled).
@export_range(0.0, 15.0, 0.1) var slow_duration: float = 0.0
## Duration in seconds of a full movement stun applied on hit (0 = disabled).
@export_range(0.0, 5.0, 0.05) var stun_duration: float = 0.0

## Runtime display name of the tower that owns this attack (populated by TowerData.clone_item).
var source_name: String = ""


## Returns a runtime copy preserving source_name.
func clone_data() -> AttackData:
	var copy: AttackData = duplicate(false) as AttackData
	copy.source_name = source_name
	return copy


## Scales this runtime copy's combat stats for target_level and accumulated TowerLevelData perks.
func apply_level_scaling(target_level: int, perks: TowerLevelData) -> void:
	var dmg_mult: float = perks.damage_multiplier if perks != null else 1.0
	if damage > 0:
		damage = maxi(1, roundi(float(damage * target_level) * dmg_mult))
	if dot_damage_per_tick > 0:
		dot_damage_per_tick = maxi(1, roundi(float(dot_damage_per_tick * target_level) * dmg_mult))
	if perks == null:
		return
	if slow_duration > 0.0 and perks.slow_strength_bonus > 0.0:
		slow_multiplier = maxf(MIN_SLOW_MULTIPLIER, slow_multiplier - perks.slow_strength_bonus)
	if perks.knockback_bonus > 0.0:
		knockback_distance = minf(MAX_KNOCKBACK_DISTANCE, knockback_distance + perks.knockback_bonus)
	if perks.stun_duration_bonus > 0.0:
		stun_duration = minf(MAX_STUN_DURATION, stun_duration + perks.stun_duration_bonus)


## Applies direct damage, crowd control, and DoTs from this attack to a struck DefenseZombie.
func apply_hit_to_zombie(target: Zombie) -> void:
	if target == null or not is_instance_valid(target):
		return
	if knockback_distance > 0.0:
		target.apply_knockback(knockback_distance)
	if slow_duration > 0.0 and slow_multiplier < 1.0:
		target.apply_slow(slow_multiplier, slow_duration)
	if stun_duration > 0.0:
		target.apply_stun(stun_duration)
	if damage > 0:
		target.take_damage(damage, source_name)
	if dot_damage_per_tick > 0 and dot_duration > 0.0:
		target.apply_dot(dot_damage_per_tick, dot_tick_interval, dot_duration, dot_tint, source_name)
