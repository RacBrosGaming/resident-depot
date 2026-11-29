class_name PuzzlePlayer
extends CharacterBody2D
## Combined puzzle-side player and upgrade cart entity.
## Moves freely along 2-wide aisles via CharacterBody2D (8-way normalized input while held)
## and switches cart animations based on carried upgrade count (0..4).

const ACTION_UP: StringName = &"puzzle_up"
const ACTION_DOWN: StringName = &"puzzle_down"
const ACTION_LEFT: StringName = &"puzzle_left"
const ACTION_RIGHT: StringName = &"puzzle_right"
const MAX_VISUAL_UPGRADES: int = 4

@export_group("Movement")
## Top-down walking speed in pixels per second (diagonals are normalized).
@export_range(20.0, 250.0, 5.0) var move_speed: float = 95.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D

## Last non-zero movement direction (snapped to cardinal axis for sprite facing).
var facing_direction: Vector2 = Vector2.DOWN
## Number of upgrades currently stacked on the cart (0..4 visual variants).
var carried_upgrade_count: int = 0

var _movement_enabled: bool = true
var _hit_tween: Tween = null


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	_update_animation(false)


func _physics_process(_delta: float) -> void:
	if not _movement_enabled:
		velocity = Vector2.ZERO
		_update_animation(false)
		return

	var input_dir: Vector2 = Input.get_vector(ACTION_LEFT, ACTION_RIGHT, ACTION_UP, ACTION_DOWN)
	velocity = input_dir * move_speed
	move_and_slide()

	var moving: bool = input_dir.length_squared() > 0.001
	if moving:
		facing_direction = input_dir.normalized()
	_update_animation(moving)


## Enables or disables player movement (e.g. during game over).
func set_movement_enabled(enabled: bool) -> void:
	_movement_enabled = enabled
	if not _movement_enabled:
		velocity = Vector2.ZERO
		_update_animation(false)


## Updates the number of carried upgrades displayed on the cart (0..4) and refreshes the sprite animation.
func set_carried_upgrade_count(count: int) -> void:
	var clamped: int = clampi(count, 0, MAX_VISUAL_UPGRADES)
	if carried_upgrade_count == clamped:
		return
	carried_upgrade_count = clamped
	_update_animation(velocity.length_squared() > 0.001)


## Plays a brief red flash when a PuzzleZombie hits the player.
func play_hit_feedback() -> void:
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	sprite.modulate = Color(1.0, 0.35, 0.35, 1.0)
	_hit_tween = create_tween()
	_hit_tween.tween_property(sprite, ^"modulate", Color.WHITE, 0.2)


## Clears velocity, resets carried cart visuals, and snaps to the specified world position.
func reset_to_position(world_pos: Vector2) -> void:
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	sprite.modulate = Color.WHITE
	velocity = Vector2.ZERO
	carried_upgrade_count = 0
	position = world_pos
	_update_animation(false)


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
