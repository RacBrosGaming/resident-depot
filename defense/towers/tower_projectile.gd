class_name TowerProjectile
extends Area2D
## Flying projectile fired by a defense tower (Nailgun, Sawblade).
## Configured via BulletAttackData with native SpriteFrames/Texture2D visuals and scene LifetimeTimer.

@onready var sprite: Sprite2D = $Sprite2D
@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var lifetime_timer: Timer = $LifetimeTimer

var attack_data: BulletAttackData = null

var _direction: Vector2 = Vector2.RIGHT
var _speed: float = 0.0
var _remaining_hits: int = 1
var _hit_zombie_ids: Dictionary = {}
var _has_hit: bool = false


func _ready() -> void:
	area_entered.connect(_on_area_entered)
	if lifetime_timer != null:
		lifetime_timer.timeout.connect(queue_free)
	_apply_visuals()


## Configures the projectile's data, travel direction, and starting world position.
func setup(data: BulletAttackData, direction: Vector2, start_pos: Vector2) -> void:
	attack_data = data
	_direction = direction.normalized() if not direction.is_zero_approx() else Vector2.RIGHT
	global_position = start_pos
	rotation = _direction.angle()
	_hit_zombie_ids.clear()
	_has_hit = false

	if attack_data != null:
		_speed = attack_data.speed
		_remaining_hits = maxi(1, attack_data.pierce_count)
		if lifetime_timer != null:
			lifetime_timer.start(maxf(0.05, attack_data.max_lifetime))
	else:
		_remaining_hits = 1
		if lifetime_timer != null:
			lifetime_timer.start(2.5)
	_apply_visuals()


func _physics_process(delta: float) -> void:
	if _has_hit:
		return
	global_position += _direction * _speed * delta


func _apply_visuals() -> void:
	if attack_data == null:
		return

	if animated_sprite != null and attack_data.sprite_frames != null:
		if sprite != null:
			sprite.visible = false
		animated_sprite.visible = true
		animated_sprite.modulate = attack_data.tint
		animated_sprite.sprite_frames = attack_data.sprite_frames
		var anims: PackedStringArray = attack_data.sprite_frames.get_animation_names()
		if not anims.is_empty():
			animated_sprite.play(anims[0])
		return

	if animated_sprite != null:
		animated_sprite.visible = false
		animated_sprite.stop()
	if sprite != null:
		sprite.visible = true
		if attack_data.texture != null:
			sprite.texture = attack_data.texture
		sprite.modulate = attack_data.tint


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

	if attack_data != null:
		attack_data.apply_hit_to_zombie(zombie)
	else:
		zombie.take_damage(1)

	_remaining_hits -= 1
	if _remaining_hits <= 0:
		_has_hit = true
		queue_free()
