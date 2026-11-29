class_name TurretZap
extends Node2D
## Short-lived non-moving electric zap arc (DeliveryMode.ZAP) spawned at a turret's outer edge
## pointing toward a zapped zombie. Plays its SpriteVisualData animation for max_lifetime seconds
## and then frees itself.

@onready var sprite: Sprite2D = $Sprite2D

var projectile_data: ProjectileData = null

var _remaining_lifetime: float = 0.18
var _elapsed_time: float = 0.0


func _ready() -> void:
	_apply_visuals()


## Configures the zap arc's data, pointing direction, and world-space origin (cage outer edge).
func setup(data: ProjectileData, direction: Vector2, start_pos: Vector2) -> void:
	projectile_data = data
	var dir: Vector2 = direction.normalized() if not direction.is_zero_approx() else Vector2.RIGHT
	global_position = start_pos
	rotation = dir.angle()
	_elapsed_time = 0.0

	if projectile_data != null:
		_remaining_lifetime = maxf(0.05, projectile_data.max_lifetime)
	else:
		_remaining_lifetime = 0.18
	_apply_visuals()


func _physics_process(delta: float) -> void:
	_elapsed_time += delta
	_advance_animation()
	_remaining_lifetime -= delta
	if _remaining_lifetime <= 0.0:
		queue_free()


func _apply_visuals() -> void:
	if sprite == null or projectile_data == null:
		return
	var vis: SpriteVisualData = projectile_data.visuals
	if vis == null or vis.texture == null:
		sprite.texture = null
		return

	vis.apply_to_sprite(sprite)
	sprite.centered = false
	var tex_size: Vector2 = vis.texture.get_size()
	var frame_w: float = maxf(1.0, tex_size.x / float(maxi(1, vis.hframes)))
	var frame_h: float = maxf(1.0, tex_size.y / float(maxi(1, vis.vframes)))
	sprite.offset = Vector2(0.0, -frame_h * 0.5) + vis.offset
	sprite.scale = Vector2(
		clampf(projectile_data.beam_length, 8.0, 320.0) / frame_w,
		clampf(projectile_data.beam_width, 4.0, 96.0) / frame_h
	)
	sprite.frame = vis.get_frame_at_time(0.0)


func _advance_animation() -> void:
	if sprite == null or projectile_data == null or projectile_data.visuals == null or not projectile_data.visuals.is_animated():
		return
	sprite.frame = projectile_data.visuals.get_frame_at_time(_elapsed_time)
