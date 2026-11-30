class_name TowerZap
extends Node2D
## Short-lived non-moving electric zap arc (ZapAttackData) spawned at a tower's outer edge
## pointing toward a zapped zombie. Plays its native SpriteFrames animation and frees itself via LifetimeTimer.

@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var lifetime_timer: Timer = $LifetimeTimer

var attack_data: ZapAttackData = null


func _ready() -> void:
	if lifetime_timer != null:
		lifetime_timer.timeout.connect(queue_free)
	_apply_visuals()


## Configures the zap arc's data, pointing direction, and world-space origin (cage outer edge).
func setup(data: ZapAttackData, direction: Vector2, start_pos: Vector2) -> void:
	attack_data = data
	var dir: Vector2 = direction.normalized() if not direction.is_zero_approx() else Vector2.RIGHT
	global_position = start_pos
	rotation = dir.angle()
	var lifetime: float = maxf(0.05, attack_data.max_lifetime) if attack_data != null else 0.18
	if lifetime_timer != null:
		lifetime_timer.start(lifetime)
	_apply_visuals()


func _apply_visuals() -> void:
	if animated_sprite == null or attack_data == null or attack_data.sprite_frames == null:
		return

	var frames: SpriteFrames = attack_data.sprite_frames
	var anims: PackedStringArray = frames.get_animation_names()
	if anims.is_empty():
		return

	var anim_name: StringName = anims[0]
	var target_len: float = attack_data.get_clamped_length()
	var target_wid: float = attack_data.get_clamped_width()
	var frame_size: Vector2 = Vector2(target_len, target_wid)
	if frames.get_frame_count(anim_name) > 0:
		var tex: Texture2D = frames.get_frame_texture(anim_name, 0)
		if tex != null:
			frame_size = tex.get_size()

	animated_sprite.sprite_frames = frames
	animated_sprite.modulate = attack_data.tint
	animated_sprite.centered = false
	animated_sprite.offset = Vector2(0.0, -frame_size.y * 0.5)
	animated_sprite.scale = Vector2(
		target_len / maxf(1.0, frame_size.x),
		target_wid / maxf(1.0, frame_size.y)
	)
	animated_sprite.play(anim_name)
