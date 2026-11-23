@tool
class_name GridMovementComponent
extends Node2D
## Reusable grid-based movement component for 2D entities aligned to a square logical grid.
## Moves its parent Node2D smoothly between discrete grid cells and reports events via signals.
## Draws a debug grid overlay in the Godot editor to verify cell alignment and footprint sizing.

## Emitted when a grid step begins.
signal move_started(from_cell: Vector2i, to_cell: Vector2i, direction: Vector2i)
## Emitted when a grid step finishes and the entity arrives at the target cell.
signal move_finished(new_cell: Vector2i)

## Size of one logical grid cell in pixels (32x32 = 2x2 art tiles of 16x16).
@export var cell_size: int = 32:
	set(value):
		cell_size = maxi(1, value)
		queue_redraw()
## Pixel offset of the logical grid origin (used when borders extend evenly to fill a viewport).
@export var grid_offset: Vector2 = Vector2.ZERO:
	set(value):
		grid_offset = value
		queue_redraw()
## Duration in seconds for one grid step tween. Set to 0.0 for instant movement.
@export_range(0.0, 1.0, 0.01) var move_duration: float = 0.12
## Transition curve used when tweening between grid cells.
@export var move_transition: Tween.TransitionType = Tween.TRANS_SINE
## Easing type used when tweening between grid cells.
@export var move_ease: Tween.EaseType = Tween.EASE_OUT

@export_group("Editor Debug")
## Draws the logical grid and current cell highlight in the editor viewport.
@export var show_debug_grid: bool = true:
	set(value):
		show_debug_grid = value
		queue_redraw()
## Number of grid cells to draw in each direction around the entity in the editor.
@export_range(1, 32, 1) var debug_grid_radius: int = 3:
	set(value):
		debug_grid_radius = value
		queue_redraw()
## Line color for surrounding debug grid cells.
@export var debug_grid_color: Color = Color(0.3, 0.85, 1.0, 0.35):
	set(value):
		debug_grid_color = value
		queue_redraw()
## Fill color for the entity's current 32x32 footprint cell.
@export var debug_current_cell_color: Color = Color(0.2, 1.0, 0.5, 0.2):
	set(value):
		debug_current_cell_color = value
		queue_redraw()
## Outline color for the entity's current 32x32 footprint cell.
@export var debug_current_cell_border_color: Color = Color(0.2, 1.0, 0.5, 0.85):
	set(value):
		debug_current_cell_border_color = value
		queue_redraw()

## Current logical grid coordinates of the parent entity.
var grid_position: Vector2i = Vector2i.ZERO
## True while a step tween is currently in progress.
var is_moving: bool = false

var _parent_node: Node2D = null
var _move_tween: Tween = null


func _ready() -> void:
	_parent_node = get_parent() as Node2D
	if Engine.is_editor_hint():
		set_notify_transform(true)
		queue_redraw()
		return
	if _parent_node == null:
		return
	snap_to_current_position()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint():
		queue_redraw()


func _draw() -> void:
	if not Engine.is_editor_hint() or not show_debug_grid or cell_size <= 0:
		return

	var size_f: float = float(cell_size)
	var half_size_f: float = size_f * 0.5
	var origin_offset: Vector2 = _get_debug_cell_origin_offset(half_size_f)

	var min_coord: float = -float(debug_grid_radius) * size_f
	var max_coord: float = float(debug_grid_radius + 1) * size_f

	# Draw grid lines covering the neighborhood around the current cell.
	for i: int in range(-debug_grid_radius, debug_grid_radius + 2):
		var offset: float = float(i) * size_f
		var v_start: Vector2 = origin_offset + Vector2(offset, min_coord)
		var v_end: Vector2 = origin_offset + Vector2(offset, max_coord)
		draw_line(v_start, v_end, debug_grid_color, 1.0)

		var h_start: Vector2 = origin_offset + Vector2(min_coord, offset)
		var h_end: Vector2 = origin_offset + Vector2(max_coord, offset)
		draw_line(h_start, h_end, debug_grid_color, 1.0)

	# Highlight the entity's current cell footprint.
	var current_cell_rect: Rect2 = Rect2(origin_offset, Vector2(size_f, size_f))
	draw_rect(current_cell_rect, debug_current_cell_color, true)
	draw_rect(current_cell_rect, debug_current_cell_border_color, false, 1.5)

	# Draw a small center marker at the current cell's anchor point.
	var center: Vector2 = origin_offset + Vector2(half_size_f, half_size_f)
	draw_circle(center, 2.0, debug_current_cell_border_color)


## Converts a logical grid cell coordinate to the world-space center of that cell.
func cell_to_world(cell: Vector2i) -> Vector2:
	var half_cell: float = float(cell_size) * 0.5
	return grid_offset + Vector2(float(cell.x * cell_size) + half_cell, float(cell.y * cell_size) + half_cell)


## Converts a world-space position to its containing logical grid cell coordinate.
func world_to_cell(world_pos: Vector2) -> Vector2i:
	var local_pos: Vector2 = world_pos - grid_offset
	return Vector2i(
		int(floor(local_pos.x / float(cell_size))),
		int(floor(local_pos.y / float(cell_size)))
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


func _get_debug_cell_origin_offset(half_size_f: float) -> Vector2:
	var parent_2d: Node2D = get_parent() as Node2D
	if parent_2d == null:
		return Vector2(-half_size_f, -half_size_f)

	var scene_tree: SceneTree = get_tree()
	if scene_tree != null and scene_tree.edited_scene_root == parent_2d:
		# When editing the entity scene directly, center the cell on the entity's local origin.
		return Vector2(-half_size_f, -half_size_f) - position

	# When placed inside a level, align the debug grid to the level's world grid coordinates.
	var current_cell: Vector2i = world_to_cell(parent_2d.position)
	var cell_top_left: Vector2 = grid_offset + Vector2(float(current_cell.x * cell_size), float(current_cell.y * cell_size))
	return (cell_top_left - parent_2d.position) - position


func _on_move_tween_finished() -> void:
	is_moving = false
	_move_tween = null
	move_finished.emit(grid_position)


func _cancel_active_tween() -> void:
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
	_move_tween = null
