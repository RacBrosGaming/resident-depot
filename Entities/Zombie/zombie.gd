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

var _path_length: float = 0.0
var _exited: bool = false


func _ready() -> void:
	loop = false
	rotates = false
	cubic_interp = false
	y_sort_enabled = true

	health_component.depleted.connect(_on_health_depleted)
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


func _cache_path_length() -> void:
	var parent_path: Path2D = get_parent() as Path2D
	if parent_path != null and parent_path.curve != null:
		_path_length = parent_path.curve.get_baked_length()


func _on_health_depleted() -> void:
	if _exited:
		return
	_exited = true
	died.emit(self)
	queue_free()
