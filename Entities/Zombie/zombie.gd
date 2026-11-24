class_name Zombie
extends PathFollow2D
## Zombie enemy that follows its parent Path2D from a top entry window down to the bottom-center exit.
## Emits reached_exit and frees itself upon reaching the end of the path (Signal UP, Call DOWN).

## Emitted when the zombie reaches the end of its Path2D (bottom-center exit).
signal reached_exit(zombie: Zombie)
## Emitted when the zombie's health reaches zero.
signal died(zombie: Zombie)

## Movement speed along the Path2D in pixels per second.
@export_range(10.0, 400.0, 1.0) var move_speed: float = 72.0

@onready var sprite: Sprite2D = $Sprite2D
@onready var health_component: HealthComponent = $HealthComponent
@onready var status_effect_component: StatusEffectComponent = $StatusEffectComponent

var _path_length: float = 0.0
var _exited: bool = false
var _flash_tween: Tween = null


func _ready() -> void:
	add_to_group(&"zombies")
	loop = false
	rotates = false
	cubic_interp = false
	y_sort_enabled = true

	health_component.damaged.connect(_on_damaged)
	health_component.depleted.connect(_on_health_depleted)
	status_effect_component.dot_tick.connect(_on_dot_tick)
	_cache_path_length()


func _physics_process(delta: float) -> void:
	if _exited:
		return
	if _path_length <= 0.0:
		_cache_path_length()
		if _path_length <= 0.0:
			return

	progress += move_speed * delta
	if progress >= _path_length:
		_exited = true
		reached_exit.emit(self)
		queue_free()


## Applies damage to this zombie via its composed HealthComponent.
func take_damage(amount: int = 1) -> void:
	health_component.take_damage(amount)


## Applies a Damage-over-Time effect via the composed StatusEffectComponent.
func apply_dot(damage_per_tick: int, tick_interval: float, duration: float) -> void:
	status_effect_component.apply_dot(damage_per_tick, tick_interval, duration)


## Returns the world-space center of the zombie's torso for turret aiming and splash distance checks.
func get_target_position() -> Vector2:
	if sprite != null:
		return sprite.global_position
	return global_position + Vector2(0.0, -16.0 * scale.y)


func _cache_path_length() -> void:
	var parent_path: Path2D = get_parent() as Path2D
	if parent_path != null and parent_path.curve != null:
		_path_length = parent_path.curve.get_baked_length()


func _on_damaged(_amount: int, _remaining_health: int) -> void:
	if sprite == null:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	sprite.modulate = Color(1.0, 0.35, 0.35, 1.0)
	_flash_tween = create_tween()
	_flash_tween.tween_property(sprite, "modulate", Color.WHITE, 0.12)


func _on_dot_tick(damage: int) -> void:
	take_damage(damage)


func _on_health_depleted() -> void:
	if _exited:
		return
	_exited = true
	died.emit(self)
	queue_free()
