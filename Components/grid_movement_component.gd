class_name GridMovementComponent
extends Node
## Reusable grid-based movement component for 2D entities aligned to a square logical grid.
## Moves its parent Node2D smoothly between discrete grid cells and reports events via signals.

## Emitted when a grid step begins.
signal move_started(from_cell: Vector2i, to_cell: Vector2i, direction: Vector2i)
## Emitted when a grid step finishes and the entity arrives at the target cell.
signal move_finished(new_cell: Vector2i)

## Pixel offset of the logical grid origin (used when the grid is centered within a viewport).
var grid_offset: Vector2 = Vector2.ZERO
## Optional per-instance cell size override (0 = read directly from GridConfig.get_shared().cell_size).
var cell_size_override: int = 0
## Duration in seconds for one grid step tween. Set to 0.0 for instant movement.
@export_range(0.0, 1.0, 0.01) var move_duration: float = 0.12
## Transition curve used when tweening between grid cells.
@export var move_transition: Tween.TransitionType = Tween.TRANS_SINE
## Easing type used when tweening between grid cells.
@export var move_ease: Tween.EaseType = Tween.EASE_OUT

## Current logical grid coordinates of the parent entity.
var grid_position: Vector2i = Vector2i.ZERO
## True while a step tween is currently in progress.
var is_moving: bool = false

var _parent_node: Node2D = null
var _move_tween: Tween = null


func _ready() -> void:
	_parent_node = get_parent() as Node2D
	if _parent_node == null:
		return
	snap_to_current_position()


## Returns the active logical cell size in pixels (directly from GridConfig unless overridden).
func get_cell_size() -> int:
	return cell_size_override if cell_size_override > 0 else GridConfig.get_shared().cell_size


## Converts a logical grid cell coordinate to the world-space center of that cell.
func cell_to_world(cell: Vector2i) -> Vector2:
	var active_size: int = get_cell_size()
	var half_cell: float = float(active_size) * 0.5
	return grid_offset + Vector2(float(cell.x * active_size) + half_cell, float(cell.y * active_size) + half_cell)


## Converts a world-space position to its containing logical grid cell coordinate.
func world_to_cell(world_pos: Vector2) -> Vector2i:
	var active_size: float = float(get_cell_size())
	var local_pos: Vector2 = world_pos - grid_offset
	return Vector2i(
		int(floor(local_pos.x / active_size)),
		int(floor(local_pos.y / active_size))
	)


## Immediately snaps the parent entity to the specified logical grid cell.
func snap_to_cell(cell: Vector2i) -> void:
	_cancel_active_tween()
	grid_position = cell
	is_moving = false
	if _parent_node != null:
		_parent_node.position = cell_to_world(cell)


## Snaps the parent entity to the center of whichever grid cell it currently occupies.
func snap_to_current_position() -> void:
	if _parent_node == null:
		return
	var current_cell: Vector2i = world_to_cell(_parent_node.position)
	snap_to_cell(current_cell)


## Moves the parent entity by a relative cell offset (e.g., Vector2i.UP, Vector2i.RIGHT).
## Returns true if the move was started, or false if already moving or direction is zero.
func move_by(direction: Vector2i) -> bool:
	if direction == Vector2i.ZERO:
		return false
	return move_to_cell(grid_position + direction)


## Moves the parent entity to the target logical grid cell.
## Returns true if the move was started, or false if already moving or target equals current cell.
func move_to_cell(target_cell: Vector2i) -> bool:
	if is_moving or _parent_node == null or target_cell == grid_position:
		return false

	var from_cell: Vector2i = grid_position
	var direction: Vector2i = target_cell - from_cell
	var target_world: Vector2 = cell_to_world(target_cell)

	grid_position = target_cell
	is_moving = true
	move_started.emit(from_cell, target_cell, direction)

	if move_duration <= 0.0:
		_parent_node.position = target_world
		is_moving = false
		move_finished.emit(grid_position)
		return true

	_cancel_active_tween()
	_move_tween = create_tween()
	_move_tween.set_trans(move_transition)
	_move_tween.set_ease(move_ease)
	_move_tween.tween_property(_parent_node, ^"position", target_world, move_duration)
	_move_tween.finished.connect(_on_move_tween_finished)
	return true


func _on_move_tween_finished() -> void:
	is_moving = false
	_move_tween = null
	move_finished.emit(grid_position)


func _cancel_active_tween() -> void:
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
	_move_tween = null
