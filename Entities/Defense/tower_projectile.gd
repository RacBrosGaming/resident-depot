class_name TurretProjectile
extends Area2D
## Projectile fired by a defense turret.
## Configured via a ProjectileData resource supporting direct damage, speed, splash AoE, and DoT.

@onready var sprite: Sprite2D = $Sprite2D

var projectile_data: ProjectileData = null

var _direction: Vector2 = Vector2.RIGHT
var _speed: float = 0.0
var _remaining_lifetime: float = 0.0
var _remaining_hits: int = 1
var _hit_zombie_ids: Dictionary = {}
var _has_hit: bool = false
var _elapsed_time: float = 0.0


func _ready() -> void:
	area_entered.connect(_on_area_entered)
	_apply_visuals()


## Configures the projectile's data, travel direction, and starting world position.
func setup(data: ProjectileData, direction: Vector2, start_pos: Vector2) -> void:
	projectile_data = data
	_direction = direction.normalized() if not direction.is_zero_approx() else Vector2.RIGHT
	global_position = start_pos
	rotation = _direction.angle()
	_hit_zombie_ids.clear()
	_has_hit = false

	if projectile_data != null:
		_speed = projectile_data.speed
		_remaining_lifetime = projectile_data.max_lifetime
		_remaining_hits = maxi(1, projectile_data.pierce_count)
	else:
		_remaining_hits = 1
	_apply_visuals()


func _physics_process(delta: float) -> void:
	if _has_hit:
		return

	global_position += _direction * _speed * delta
	_advance_animation(delta)
	_remaining_lifetime -= delta
	if _remaining_lifetime <= 0.0:
		queue_free()


func _apply_visuals() -> void:
	if sprite == null or projectile_data == null:
		return
	_elapsed_time = 0.0
	if projectile_data.visuals != null and projectile_data.visuals.apply_to_sprite(sprite):
		return
	var fallback_tint: Color = projectile_data.visuals.tint if projectile_data.visuals != null else Color.WHITE
	sprite.modulate = fallback_tint
	sprite.hframes = 1
	sprite.vframes = 1
	sprite.frame = 0


func _advance_animation(delta: float) -> void:
	if sprite == null or projectile_data == null or projectile_data.visuals == null or not projectile_data.visuals.is_animated():
		return
	_elapsed_time += delta
	sprite.frame = projectile_data.visuals.get_frame_at_time(_elapsed_time)


func _on_area_entered(area: Area2D) -> void:
	if _has_hit:
		return

	var zombie: Zombie = area.get_parent() as Zombie
	if zombie == null or not is_instance_valid(zombie):
		return

	var zombie_id: int = zombie.get_instance_id()
	if _hit_zombie_ids.has(zombie_id):
		return
	_hit_zombie_ids[zombie_id] = true

	_apply_impact(zombie)
	_remaining_hits -= 1
	if _remaining_hits <= 0:
		_has_hit = true
		queue_free()


func _apply_impact(primary_target: Zombie) -> void:
	if projectile_data != null:
		projectile_data.apply_hit_to_zombie(primary_target, global_position, get_tree())
	else:
		primary_target.take_damage(1)
