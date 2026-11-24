class_name PuzzlePlayer
extends Node2D
## Puzzle-side player entity (32x64 sprite anchored to a 32x32 feet footprint).
## Reads puzzle movement input and emits move_requested upward for the level to validate.

## Emitted when the player inputs a cardinal step direction on the puzzle grid.
signal move_requested(direction: Vector2i)
## Emitted when the player finishes stepping onto a new grid cell.
signal step_completed(new_cell: Vector2i)

const ACTION_UP: StringName = &"puzzle_up"
const ACTION_DOWN: StringName = &"puzzle_down"
const ACTION_LEFT: StringName = &"puzzle_left"
const ACTION_RIGHT: StringName = &"puzzle_right"

@onready var grid_movement: GridMovementComponent = $GridMovementComponent
@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D

## Last non-zero cardinal direction the player faced.
var facing_direction: Vector2i = Vector2i.DOWN

var _occlusion_tween: Tween = null


func _ready() -> void:
	grid_movement.move_finished.connect(_on_grid_move_finished)
	_update_animation(false)


## Fades the player slightly when standing directly south of the upgrade box so the box stays visible.
func set_occluding_box(occluding: bool) -> void:
	var target_alpha: float = 0.55 if occluding else 1.0
	if is_equal_approx(sprite.modulate.a, target_alpha):
		return
	if _occlusion_tween != null and _occlusion_tween.is_valid():
		_occlusion_tween.kill()
	_occlusion_tween = create_tween()
	_occlusion_tween.tween_property(sprite, ^"modulate:a", target_alpha, 0.1)


func _process(_delta: float) -> void:
	if grid_movement.is_moving:
		return

	var direction: Vector2i = _read_cardinal_input()
	if direction == Vector2i.ZERO:
		return

	facing_direction = direction
	_update_animation(false)
	if move_requested.get_connections().is_empty():
		move_in_direction(direction)
	else:
		move_requested.emit(direction)


## Returns the player's current logical grid cell.
func get_grid_position() -> Vector2i:
	return grid_movement.grid_position


## Returns true while the player is tweening between grid cells.
func is_moving() -> bool:
	return grid_movement.is_moving


## Immediately places the player at the specified logical grid cell.
func set_grid_position(cell: Vector2i) -> void:
	grid_movement.snap_to_cell(cell)
	_update_animation(false)


## Smoothly moves the player to the specified logical grid cell.
func move_to_cell(target_cell: Vector2i) -> bool:
	var direction: Vector2i = target_cell - grid_movement.grid_position
	if direction != Vector2i.ZERO:
		facing_direction = direction
	var started: bool = grid_movement.move_to_cell(target_cell)
	_update_animation(started)
	return started


## Executes a validated cardinal grid step.
func move_in_direction(direction: Vector2i) -> bool:
	if direction == Vector2i.ZERO:
		return false
	facing_direction = direction
	var started: bool = grid_movement.move_by(direction)
	_update_animation(started)
	return started


func _read_cardinal_input() -> Vector2i:
	# Trigger one move check per discrete key press so held keys do not cause accidental damage at turns.
	if Input.is_action_just_pressed(ACTION_UP):
		return Vector2i.UP
	if Input.is_action_just_pressed(ACTION_DOWN):
		return Vector2i.DOWN
	if Input.is_action_just_pressed(ACTION_LEFT):
		return Vector2i.LEFT
	if Input.is_action_just_pressed(ACTION_RIGHT):
		return Vector2i.RIGHT
	return Vector2i.ZERO


func _on_grid_move_finished(new_cell: Vector2i) -> void:
	_update_animation(false)
	step_completed.emit(new_cell)


func _update_animation(moving: bool) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return

	var anim_name: StringName
	if absi(facing_direction.x) > absi(facing_direction.y):
		anim_name = &"walk_left" if moving else &"idle_left"
		sprite.flip_h = facing_direction.x > 0
	else:
		sprite.flip_h = false
		if facing_direction.y < 0:
			anim_name = &"walk_up" if moving else &"idle_up"
		else:
			anim_name = &"walk_down" if moving else &"idle_down"

	if sprite.sprite_frames.has_animation(anim_name) and (sprite.animation != anim_name or not sprite.is_playing()):
		sprite.play(anim_name)
