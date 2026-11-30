class_name Zombie
extends PathFollow2D
## Zombie enemy that follows its parent Path2D from a top entry window down to the bottom-center exit.
## Emits reached_exit and frees itself upon reaching the end of the path (Signal UP, Call DOWN).

## Emitted when the zombie reaches the end of its Path2D (bottom-center exit).
signal reached_exit(zombie: Zombie)
## Emitted whenever the zombie takes damage (direct hit, DoT tick, or lethal blow).
signal damaged(zombie: Zombie, amount: int, remaining_health: int)
## Emitted when the zombie's health reaches zero, carrying the kill attribution source name.
signal died(zombie: Zombie, source_name: String)

## Movement speed along the Path2D in pixels per second.
@export_range(10.0, 250.0, 1.0) var move_speed: float = 36.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var hitbox: Area2D = $Hitbox
@onready var health_component: HealthComponent = $HealthComponent
@onready var status_effect_component: StatusEffectComponent = $StatusEffectComponent

const DEFAULT_DAMAGE_FLASH: Color = Color(1.0, 0.35, 0.35, 1.0)

var _path_length: float = 0.0
var _exited: bool = false
var _flash_tween: Tween = null
var _facing_direction: Vector2 = Vector2.DOWN
var _base_tint: Color = Color.WHITE
var _next_flash_color: Color = DEFAULT_DAMAGE_FLASH
var _last_damage_source: String = "Unknown"
var _dot_damage_source: String = ""


func _ready() -> void:
	add_to_group(&"zombies")
	loop = false
	rotates = false
	cubic_interp = false

	health_component.damaged.connect(_on_damaged)
	health_component.depleted.connect(_on_health_depleted)
	status_effect_component.dot_tick.connect(_on_dot_tick)
	status_effect_component.active_effects_changed.connect(_update_base_tint)
	_cache_path_length()
	_update_animation(false)


func _physics_process(delta: float) -> void:
	if _exited:
		return
	if _path_length <= 0.0:
		_cache_path_length()
		if _path_length <= 0.0:
			_update_animation(false)
			return

	var prev_pos: Vector2 = global_position
	var speed_mult: float = status_effect_component.get_speed_multiplier() if status_effect_component != null else 1.0
	progress += move_speed * speed_mult * delta
	var move_delta: Vector2 = global_position - prev_pos
	if not move_delta.is_zero_approx():
		_facing_direction = move_delta.normalized()
		_update_animation(true)
	else:
		_update_animation(false)

	if progress >= _path_length:
		_exited = true
		reached_exit.emit(self)
		queue_free()


## Applies damage to this zombie via its composed HealthComponent.
func take_damage(amount: int = 1, source_name: String = "") -> void:
	if not source_name.is_empty():
		_last_damage_source = source_name
	health_component.take_damage(amount)


## Sets this zombie's max and current health (used by ZombieWaveManager for per-wave scaling).
func set_max_health(new_max_health: int) -> void:
	var clamped: int = maxi(1, new_max_health)
	if health_component != null:
		health_component.set_health_values(clamped, clamped)


## Immediately kills this zombie without emitting reached_exit.
func kill(source_name: String = "") -> void:
	if _exited:
		return
	if not source_name.is_empty():
		_last_damage_source = source_name
	if health_component != null and not health_component.is_depleted():
		health_component.take_damage(health_component.current_health)
	else:
		_on_health_depleted()


## Applies a Damage-over-Time effect via the composed StatusEffectComponent.
func apply_dot(
	damage_per_tick: int,
	tick_interval: float,
	duration: float,
	tint: Color = Color(1.0, 0.45, 0.2, 1.0),
	source_name: String = ""
) -> void:
	if not source_name.is_empty():
		_dot_damage_source = source_name
	status_effect_component.apply_dot(damage_per_tick, tick_interval, duration, tint)


## Applies a movement speed slow via the composed StatusEffectComponent.
func apply_slow(
	speed_multiplier: float,
	duration: float,
	tint: Color = Color(0.35, 0.78, 1.0, 1.0)
) -> void:
	status_effect_component.apply_slow(speed_multiplier, duration, tint)


## Applies a brief movement stun via the composed StatusEffectComponent with a shock flash.
func apply_stun(duration: float, tint: Color = Color(0.45, 0.95, 1.0, 1.0)) -> void:
	if duration <= 0.0:
		return
	_next_flash_color = Color(
		minf(1.5, tint.r * 1.35 + 0.25),
		minf(1.5, tint.g * 1.35 + 0.25),
		minf(1.5, tint.b * 1.35 + 0.25),
		1.0
	)
	status_effect_component.apply_stun(duration, tint)


## Pushes this zombie backward along its Path2D by distance_px pixels.
func apply_knockback(distance_px: float) -> void:
	if _exited or distance_px <= 0.0:
		return
	progress = maxf(0.0, progress - distance_px)


## Returns the world-space center of the zombie's torso for tower aiming and splash distance checks.
func get_target_position() -> Vector2:
	if hitbox != null:
		return hitbox.global_position
	if sprite != null:
		return sprite.global_position
	return global_position


func _update_animation(is_moving: bool) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return

	var anim_name: StringName
	if absf(_facing_direction.x) > absf(_facing_direction.y):
		anim_name = &"walk_left" if is_moving else &"idle_left"
		sprite.flip_h = _facing_direction.x > 0.0
	else:
		sprite.flip_h = false
		if _facing_direction.y < 0.0:
			anim_name = &"walk_up" if is_moving else &"idle_up"
		else:
			anim_name = &"walk_down" if is_moving else &"idle_down"

	if sprite.sprite_frames.has_animation(anim_name) and (sprite.animation != anim_name or not sprite.is_playing()):
		sprite.play(anim_name)


func _cache_path_length() -> void:
	var parent_path: Path2D = get_parent() as Path2D
	if parent_path != null and parent_path.curve != null:
		_path_length = parent_path.curve.get_baked_length()


func _update_base_tint() -> void:
	if status_effect_component != null and status_effect_component.has_active_effects():
		_base_tint = Color.WHITE.lerp(status_effect_component.get_blended_tint(), 0.48)
	else:
		_base_tint = Color.WHITE
	if sprite != null and (_flash_tween == null or not _flash_tween.is_valid()):
		sprite.modulate = _base_tint


func _on_damaged(amount: int, remaining_health: int) -> void:
	damaged.emit(self, amount, remaining_health)
	if sprite == null:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	var flash_col: Color = _next_flash_color
	_next_flash_color = DEFAULT_DAMAGE_FLASH
	sprite.modulate = flash_col
	_flash_tween = create_tween()
	_flash_tween.tween_property(sprite, ^"modulate", _base_tint, 0.14)


func _on_dot_tick(damage: int, tint: Color, source_name: String) -> void:
	# Brighten the DoT color slightly so every DoT tick flashes visibly above the resting DoT tint.
	_next_flash_color = Color(
		minf(1.5, tint.r * 1.35 + 0.25),
		minf(1.5, tint.g * 1.35 + 0.25),
		minf(1.5, tint.b * 1.35 + 0.25),
		1.0
	)
	var resolved_source: String = source_name if not source_name.is_empty() else _dot_damage_source
	take_damage(damage, resolved_source)


func _on_health_depleted() -> void:
	if _exited:
		return
	_exited = true
	died.emit(self, _last_damage_source)
	queue_free()
