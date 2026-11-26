class_name TurretProjectile
extends Area2D
## Projectile fired by a defense turret.
## Configured via a ProjectileData resource supporting direct damage, speed, splash AoE, and DoT.

@onready var sprite: Sprite2D = $Sprite2D

var projectile_data: ProjectileData = null

var _direction: Vector2 = Vector2.RIGHT
var _speed: float = 0.0
var _remaining_lifetime: float = 0.0
var _has_hit: bool = false
var _total_frames: int = 1
var _animate: bool = false
var _animation_fps: float = 0.0
var _frame_timer: float = 0.0
var _current_frame: int = 0


func _ready() -> void:
	area_entered.connect(_on_area_entered)
	_apply_visuals()


## Configures the projectile's data, travel direction, and starting world position.
func setup(data: ProjectileData, direction: Vector2, start_pos: Vector2) -> void:
	projectile_data = data
	_direction = direction.normalized() if not direction.is_zero_approx() else Vector2.RIGHT
	global_position = start_pos
	rotation = _direction.angle()

	if projectile_data != null:
		_speed = projectile_data.speed
		_remaining_lifetime = projectile_data.max_lifetime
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
	if projectile_data.texture != null:
		sprite.texture = projectile_data.texture
	sprite.modulate = projectile_data.tint
	sprite.hframes = maxi(1, projectile_data.hframes)
	sprite.vframes = maxi(1, projectile_data.vframes)
	_total_frames = sprite.hframes * sprite.vframes
	_animate = projectile_data.animate
	_animation_fps = projectile_data.animation_fps
	_current_frame = clampi(projectile_data.frame, 0, _total_frames - 1)
	_frame_timer = 0.0
	sprite.frame = _current_frame


func _advance_animation(delta: float) -> void:
	if sprite == null or not _animate or _total_frames <= 1 or _animation_fps <= 0.0:
		return
	var frame_duration: float = 1.0 / _animation_fps
	_frame_timer += delta
	if _frame_timer >= frame_duration:
		var steps: int = int(_frame_timer / frame_duration)
		_frame_timer -= float(steps) * frame_duration
		_current_frame = (_current_frame + steps) % _total_frames
		sprite.frame = _current_frame


func _on_area_entered(area: Area2D) -> void:
	if _has_hit:
		return

	var zombie: Zombie = area.get_parent() as Zombie
	if zombie == null or not is_instance_valid(zombie):
		return

	_has_hit = true
	_apply_impact(zombie)
	queue_free()


func _apply_impact(primary_target: Zombie) -> void:
	var direct_damage: int = projectile_data.damage if projectile_data != null else 1
	primary_target.take_damage(direct_damage)
	_apply_dot_if_configured(primary_target)

	if projectile_data == null or projectile_data.splash_radius <= 0.0:
		return

	var splash_dmg: int = projectile_data.splash_damage if projectile_data.splash_damage > 0 else direct_damage
	var radius_sq: float = projectile_data.splash_radius * projectile_data.splash_radius
	var impact_pos: Vector2 = global_position

	for node: Node in get_tree().get_nodes_in_group(&"zombies"):
		var nearby: Zombie = node as Zombie
		if nearby == null or nearby == primary_target or not is_instance_valid(nearby):
			continue
		if impact_pos.distance_squared_to(nearby.get_target_position()) <= radius_sq:
			nearby.take_damage(splash_dmg)
			_apply_dot_if_configured(nearby)


func _apply_dot_if_configured(target: Zombie) -> void:
	if projectile_data == null:
		return
	if projectile_data.dot_damage_per_tick > 0 and projectile_data.dot_duration > 0.0:
		var base_color: Color = projectile_data.tint if projectile_data.tint != Color.WHITE else Color(1.0, 0.45, 0.2, 1.0)
		target.apply_dot(
			projectile_data.dot_damage_per_tick,
			projectile_data.dot_tick_interval,
			projectile_data.dot_duration,
			base_color
		)
	for extra: Dictionary in projectile_data.extra_dots:
		var dmg: int = int(extra.get("damage", 0))
		var interval: float = float(extra.get("interval", 0.5))
		var duration: float = float(extra.get("duration", 0.0))
		var dot_color: Color = _resolve_dot_color(extra)
		if dmg > 0 and duration > 0.0:
			target.apply_dot(dmg, interval, duration, dot_color)


func _resolve_dot_color(extra: Dictionary) -> Color:
	if extra.has("color"):
		return extra["color"] as Color
	var tag: String = str(extra.get("tag", "")).to_lower()
	if tag == "poison":
		return Color(0.42, 0.95, 0.35, 1.0)
	if tag == "fire":
		return Color(1.0, 0.42, 0.15, 1.0)
	return Color(1.0, 0.5, 0.25, 1.0)
