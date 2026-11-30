class_name TowerBeam
extends Area2D
## Continuous muzzle-attached beam/stream attack (Vacuum, Flamethrower, Pressure Washer)
## driven by BeamAttackData and native AnimatedSprite2D ("ignite" -> "loop" animations).

@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var collision_shape: CollisionShape2D = $CollisionShape2D
@onready var fallback_line: Line2D = $FallbackLine

var attack_data: BeamAttackData = null

var _is_active: bool = false
var _effective_length: float = 72.0
var _effective_width: float = 20.0


func _ready() -> void:
	visible = false
	monitoring = false
	if animated_sprite != null and not animated_sprite.animation_finished.is_connected(_on_animation_finished):
		animated_sprite.animation_finished.connect(_on_animation_finished)


## Configures the beam geometry and visuals from BeamAttackData.
func configure(data: BeamAttackData) -> void:
	attack_data = data
	if attack_data == null:
		set_active(false)
		return

	_effective_length = attack_data.get_clamped_length()
	_effective_width = attack_data.get_clamped_width()

	_sync_hitbox()
	_sync_visuals()


## Turns the beam on or off. Enabling plays "ignite" (if present) then transitions to "loop".
func set_active(active: bool) -> void:
	if _is_active == active:
		return
	_is_active = active
	visible = active
	monitoring = active
	if animated_sprite == null or animated_sprite.sprite_frames == null:
		return
	if active:
		_play_start_animation()
	else:
		animated_sprite.stop()


## Returns every unique valid Zombie currently overlapping this active beam.
func collect_overlapping_zombies() -> Array[Zombie]:
	var hit_zombies: Array[Zombie] = []
	if not _is_active:
		return hit_zombies
	var seen_ids: Dictionary = {}
	for area: Area2D in get_overlapping_areas():
		if area == null or not is_instance_valid(area):
			continue
		var zombie: Zombie = area.get_parent() as Zombie
		if zombie == null or not is_instance_valid(zombie):
			continue
		var z_id: int = zombie.get_instance_id()
		if seen_ids.has(z_id):
			continue
		seen_ids[z_id] = true
		hit_zombies.append(zombie)
	return hit_zombies


func _play_start_animation() -> void:
	var frames: SpriteFrames = animated_sprite.sprite_frames
	if frames == null:
		return
	if frames.has_animation(&"ignite"):
		animated_sprite.play(&"ignite")
	elif frames.has_animation(&"loop"):
		animated_sprite.play(&"loop")
	else:
		var anims: PackedStringArray = frames.get_animation_names()
		if not anims.is_empty():
			animated_sprite.play(anims[0])


func _on_animation_finished() -> void:
	if not _is_active or animated_sprite == null or animated_sprite.sprite_frames == null:
		return
	if animated_sprite.animation == &"ignite" and animated_sprite.sprite_frames.has_animation(&"loop"):
		animated_sprite.play(&"loop")


func _sync_hitbox() -> void:
	if collision_shape == null:
		return
	var rect: RectangleShape2D = collision_shape.shape as RectangleShape2D
	if rect == null:
		rect = RectangleShape2D.new()
		collision_shape.shape = rect
	rect.size = Vector2(_effective_length, _effective_width)
	collision_shape.position = Vector2(_effective_length * 0.5, 0.0)


func _sync_visuals() -> void:
	if attack_data == null:
		return

	var frames: SpriteFrames = attack_data.sprite_frames
	var has_frames: bool = frames != null and frames.get_animation_names().size() > 0

	if animated_sprite != null:
		animated_sprite.visible = has_frames
		if has_frames:
			animated_sprite.sprite_frames = frames
			animated_sprite.modulate = attack_data.tint
			var ref_size: Vector2 = _resolve_frame_size(frames)
			animated_sprite.centered = false
			animated_sprite.offset = Vector2(0.0, -ref_size.y * 0.5)
			animated_sprite.scale = Vector2(
				_effective_length / maxf(1.0, ref_size.x),
				_effective_width / maxf(1.0, ref_size.y)
			)
			if _is_active:
				_play_start_animation()

	if fallback_line != null:
		fallback_line.visible = not has_frames
		if not has_frames:
			fallback_line.points = PackedVector2Array([Vector2.ZERO, Vector2(_effective_length, 0.0)])
			fallback_line.width = _effective_width
			fallback_line.default_color = attack_data.tint if attack_data.tint != Color.WHITE else Color(1.0, 0.45, 0.15, 0.85)


func _resolve_frame_size(frames: SpriteFrames) -> Vector2:
	for anim_name: StringName in [&"loop", &"ignite"]:
		if frames.has_animation(anim_name) and frames.get_frame_count(anim_name) > 0:
			var tex: Texture2D = frames.get_frame_texture(anim_name, 0)
			if tex != null:
				return tex.get_size()
	var anims: PackedStringArray = frames.get_animation_names()
	if not anims.is_empty() and frames.get_frame_count(anims[0]) > 0:
		var fallback_tex: Texture2D = frames.get_frame_texture(anims[0], 0)
		if fallback_tex != null:
			return fallback_tex.get_size()
	return Vector2(_effective_length, _effective_width)
