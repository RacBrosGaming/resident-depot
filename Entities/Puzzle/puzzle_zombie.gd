class_name PuzzleZombie
extends Node2D
## Zombie enemy that traverses the puzzle AStar2D grid toward the PuzzlePlayer.
## Uses GridMovementComponent for cell-to-cell movement and reports arrival/step requests upward.

## Emitted when the zombie finishes stepping onto a new grid cell.
signal cell_entered(zombie: PuzzleZombie, cell: Vector2i)
## Emitted when the zombie is ready to take its next step along the puzzle AStar2D grid.
signal step_requested(zombie: PuzzleZombie)

## Duration in seconds to walk across a single grid cell.
@export_range(0.05, 2.0, 0.05) var step_duration: float = 0.45
## Brief pause in seconds between consecutive grid steps.
@export_range(0.0, 2.0, 0.05) var step_pause: float = 0.05

@onready var grid_movement: GridMovementComponent = $GridMovementComponent
@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D

## Last non-zero cardinal direction the zombie faced.
var facing_direction: Vector2i = Vector2i.DOWN
## Grid cell occupied immediately before the current step (used to prevent pass-through collisions).
var previous_grid_position: Vector2i = Vector2i.ZERO

var _active: bool = true
var _pause_timer: float = 0.0


func _ready() -> void:
	grid_movement.move_duration = step_duration
	grid_movement.move_started.connect(_on_grid_move_started)
	grid_movement.move_finished.connect(_on_grid_move_finished)
	_update_animation(false)


func _process(delta: float) -> void:
	if not _active or grid_movement.is_moving:
		return

	if _pause_timer > 0.0:
		_pause_timer -= delta
		return

	step_requested.emit(self)
	if not grid_movement.is_moving:
		# Avoid emitting every frame if no valid step was started.
		_pause_timer = maxf(step_pause, 0.1)


## Configures the zombie's GridMovementComponent to match the active PuzzleGrid layout.
func configure_grid(grid_offset: Vector2, cell_size_override: int) -> void:
	grid_movement.grid_offset = grid_offset
	grid_movement.cell_size_override = cell_size_override


## Enables or pauses autonomous grid stepping (e.g. disabled on game over).
func set_active(active: bool) -> void:
	_active = active
	if not _active:
		_update_animation(false)


## Returns the zombie's current logical grid cell.
func get_grid_position() -> Vector2i:
	return grid_movement.grid_position


## Returns true while the zombie is tweening between grid cells.
func is_moving() -> bool:
	return grid_movement.is_moving


## Immediately snaps the zombie to the specified logical grid cell.
func set_grid_position(cell: Vector2i) -> void:
	previous_grid_position = cell
	grid_movement.snap_to_cell(cell)
	_pause_timer = step_pause
	_update_animation(false)


## Smoothly moves the zombie to the specified adjacent logical grid cell.
func move_to_cell(target_cell: Vector2i) -> bool:
	var direction: Vector2i = target_cell - grid_movement.grid_position
	if direction != Vector2i.ZERO:
		facing_direction = direction
	var started: bool = grid_movement.move_to_cell(target_cell)
	_update_animation(started)
	return started


func _on_grid_move_started(from_cell: Vector2i, _to_cell: Vector2i, _direction: Vector2i) -> void:
	previous_grid_position = from_cell


func _on_grid_move_finished(new_cell: Vector2i) -> void:
	previous_grid_position = new_cell
	_pause_timer = step_pause
	_update_animation(false)
	cell_entered.emit(self, new_cell)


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
