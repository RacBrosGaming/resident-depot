class_name PuzzlePlayer
extends CharacterBody2D
## Combined puzzle-side player and upgrade cart entity.
## Moves freely along 2-wide aisles via CharacterBody2D (8-way normalized input while held),
## tracks health via HealthComponent, plays sequential hurt SFX on hit, and switches cart
## animations based on carried upgrade count (0..4).

## Emitted whenever the player's health changes.
signal health_changed(current_health: int, max_health: int)
## Emitted when the player's health reaches zero.
signal died()

const ACTION_UP: StringName = &"puzzle_up"
const ACTION_DOWN: StringName = &"puzzle_down"
const ACTION_LEFT: StringName = &"puzzle_left"
const ACTION_RIGHT: StringName = &"puzzle_right"
const MAX_VISUAL_UPGRADES: int = 4

@export_group("Movement")
## Top-down walking speed in pixels per second (diagonals are normalized).
@export_range(20.0, 250.0, 5.0) var move_speed: float = 95.0

@export_group("Audio")
## Hurt sound effects played sequentially (1 -> 2 -> 3) each time the player is hit.
@export var hurt_sounds: Array[AudioStream] = [
	preload("res://Music/SFX/storage_dude_hurt_1.wav"),
	preload("res://Music/SFX/storage_dude_hurt_2.wav"),
	preload("res://Music/SFX/storage_dude_hurt_3.wav"),
]

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var health_component: HealthComponent = $HealthComponent
@onready var hurt_audio_player: AudioStreamPlayer2D = $HurtAudioPlayer
@onready var walk_audio_player: AudioStreamPlayer2D = $WalkAudioPlayer

## Last non-zero movement direction (snapped to cardinal axis for sprite facing).
var facing_direction: Vector2 = Vector2.DOWN
## Number of upgrades currently stacked on the cart (0..4 visual variants).
var carried_upgrade_count: int = 0

var _movement_enabled: bool = true
var _is_walking: bool = false
var _hit_tween: Tween = null
var _hurt_sound_index: int = 0


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	if health_component != null:
		if not health_component.damaged.is_connected(_on_health_damaged):
			health_component.damaged.connect(_on_health_damaged)
		if not health_component.health_changed.is_connected(_on_health_changed):
			health_component.health_changed.connect(_on_health_changed)
		if not health_component.depleted.is_connected(_on_health_depleted):
			health_component.depleted.connect(_on_health_depleted)
	if walk_audio_player != null and not walk_audio_player.finished.is_connected(_on_walk_audio_finished):
		walk_audio_player.finished.connect(_on_walk_audio_finished)
	_update_animation(false)


func _physics_process(_delta: float) -> void:
	if not _movement_enabled:
		velocity = Vector2.ZERO
		_update_animation(false)
		_update_walk_audio(false)
		return

	var input_dir: Vector2 = Input.get_vector(ACTION_LEFT, ACTION_RIGHT, ACTION_UP, ACTION_DOWN)
	velocity = input_dir * move_speed
	move_and_slide()

	var moving: bool = input_dir.length_squared() > 0.001
	if moving:
		facing_direction = input_dir.normalized()
	_update_animation(moving)
	_update_walk_audio(moving)


## Enables or disables player movement (e.g. during game over).
func set_movement_enabled(enabled: bool) -> void:
	_movement_enabled = enabled
	if not _movement_enabled:
		velocity = Vector2.ZERO
		_update_animation(false)
		_update_walk_audio(false)


## Updates the number of carried upgrades displayed on the cart (0..4) and refreshes the sprite animation.
func set_carried_upgrade_count(count: int) -> void:
	var clamped: int = clampi(count, 0, MAX_VISUAL_UPGRADES)
	if carried_upgrade_count == clamped:
		return
	carried_upgrade_count = clamped
	_update_animation(velocity.length_squared() > 0.001)


## Applies damage to the player via HealthComponent, triggering hit feedback, sequential hurt SFX,
## and emitting `died` when health reaches zero.
func take_damage(amount: int = 1) -> void:
	if health_component == null or health_component.is_depleted():
		return
	health_component.take_damage(amount)


## Restores health back to max_health and resets the hurt SFX sequence back to sound 1.
func reset_health() -> void:
	_hurt_sound_index = 0
	if health_component != null:
		health_component.reset_health()


## Returns the player's current remaining health.
func get_current_health() -> int:
	return health_component.current_health if health_component != null else 0


## Plays a brief red flash when a PuzzleZombie hits the player.
func play_hit_feedback() -> void:
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	sprite.modulate = Color(1.0, 0.35, 0.35, 1.0)
	_hit_tween = create_tween()
	_hit_tween.tween_property(sprite, ^"modulate", Color.WHITE, 0.2)


func _play_next_hurt_sound() -> void:
	if hurt_audio_player == null or hurt_sounds.is_empty():
		return
	var stream: AudioStream = hurt_sounds[_hurt_sound_index]
	_hurt_sound_index = (_hurt_sound_index + 1) % hurt_sounds.size()
	if stream != null:
		hurt_audio_player.stream = stream
		hurt_audio_player.play()


func _on_health_damaged(_amount: int, _remaining_health: int) -> void:
	play_hit_feedback()
	_play_next_hurt_sound()


func _on_health_changed(current_health: int, max_health: int) -> void:
	health_changed.emit(current_health, max_health)


func _on_health_depleted() -> void:
	set_movement_enabled(false)
	died.emit()


## Clears velocity, resets carried cart visuals, and snaps to the specified world position.
func reset_to_position(world_pos: Vector2) -> void:
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	sprite.modulate = Color.WHITE
	velocity = Vector2.ZERO
	carried_upgrade_count = 0
	position = world_pos
	_update_animation(false)
	_update_walk_audio(false)


func _update_walk_audio(moving: bool) -> void:
	_is_walking = moving
	if walk_audio_player == null or walk_audio_player.stream == null:
		return
	if moving:
		if not walk_audio_player.playing:
			walk_audio_player.play()
	elif walk_audio_player.playing:
		walk_audio_player.stop()


func _on_walk_audio_finished() -> void:
	if _is_walking and _movement_enabled and walk_audio_player != null and walk_audio_player.stream != null:
		walk_audio_player.play()


func _update_animation(moving: bool) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return

	var base_name: String
	if absf(facing_direction.x) > absf(facing_direction.y):
		base_name = "walk_left" if moving else "idle_left"
		sprite.flip_h = facing_direction.x > 0.0
	else:
		sprite.flip_h = false
		if facing_direction.y < 0.0:
			base_name = "walk_up" if moving else "idle_up"
		else:
			base_name = "walk_down" if moving else "idle_down"

	var tier: int = clampi(carried_upgrade_count, 0, MAX_VISUAL_UPGRADES)
	var anim_name: StringName = StringName("%s_%d" % [base_name, tier])
	if not sprite.sprite_frames.has_animation(anim_name):
		anim_name = StringName(base_name)

	if sprite.sprite_frames.has_animation(anim_name) and (sprite.animation != anim_name or not sprite.is_playing()):
		sprite.play(anim_name)
