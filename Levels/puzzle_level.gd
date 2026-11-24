class_name PuzzleLevel
extends Node2D
## Independently runnable right-side puzzle area.
## Coordinates PuzzleGrid (AStar2D), PuzzlePlayer, and UpgradeBox:
## - Any move onto a connected path tile is valid (including backtracking).
## - Moving off the path damages the UpgradeBox; if destroyed, resets to the last checkpoint with a fresh box.
## - Reaching dead-end branches upgrades the box tier before returning to the main path.
## - Reaching the top-center door delivers the upgrade and prepares the next run.

## Emitted when the upgrade box is pushed through the top-center door.
signal upgrade_delivered(upgrade_tier: int)
## Emitted when a puzzle level is completed and advances to the next difficulty tier.
signal puzzle_level_completed(completed_count: int, next_cell_size: int)
## Emitted when a dead-end branch bonus is collected.
signal branch_bonus_collected(branch_index: int, new_upgrade_tier: int)
## Emitted when the player reaches a checkpoint on the main path.
signal checkpoint_reached(checkpoint_step: int)
## Emitted when the upgrade box breaks and resets to the last checkpoint or start.
signal upgrade_lost(reset_step: int)
## Emitted if zombie knockback pushes the puzzle all the way back to the start.
signal pushed_back_to_start()

@export_group("Difficulty Scaling")
## Cell size change applied every cell_size_levels_per_step levels (0 keeps the fixed 10x10 retro grid).
@export var cell_size_modifier: int = 0
## Number of completed levels before applying cell_size_modifier.
@export_range(1, 20, 1) var cell_size_levels_per_step: int = 2
## Minimum allowed cell size if cell_size_modifier is negative.
@export var min_cell_size: int = 32

## Starting main-path step count on level 1 (ignoring branches).
@export var starting_step_target: int = 14
## Steps added to the main-path target each completed level.
@export var step_target_modifier: int = 4
## Maximum capped step target (beyond this, minimum stays at max_step_target and maximum is uncapped).
@export var max_step_target: int = 34

## Starting number of dead-end branches on level 1.
@export var starting_branch_count: int = 1
## Dead-end branches added each completed level.
@export var branch_count_modifier: int = 1
## Maximum allowed dead-end branches.
@export var max_branch_count: int = 4

## Scales player and box visually to match the active cell size relative to grid_config.art_tile_size.
@export var scale_entities_to_cell_size: bool = true

@onready var camera: Camera2D = $Camera2D
@onready var puzzle_grid: PuzzleGrid = $PuzzleGrid
@onready var player: PuzzlePlayer = $Entities/PuzzlePlayer
@onready var upgrade_box: UpgradeBox = $Entities/UpgradeBox

## Number of puzzle levels completed so far (controls difficulty cell size progression).
var completed_levels: int = 0
## Current upgrade tier (1 = base upgrade, increases +1 per dead-end branch collected).
var current_upgrade_tier: int = 1

var _last_checkpoint_step: int = 1
var _visited_branches: Array[int] = []
var _move_history: Array[Dictionary] = []


func _ready() -> void:
	player.move_requested.connect(_on_player_move_requested)
	upgrade_box.box_destroyed.connect(_on_upgrade_box_destroyed)
	_start_new_run(false)


## Returns the target cell size for the current number of completed puzzle levels.
func get_current_difficulty_cell_size() -> int:
	var base_cell_size: int = GridConfig.get_shared().cell_size
	if cell_size_modifier == 0:
		return base_cell_size
	var steps: int = floori(float(completed_levels) / float(cell_size_levels_per_step))
	return maxi(min_cell_size, base_cell_size + steps * cell_size_modifier)


## Returns Vector2i(min_steps, max_steps) for the current level (-1 max_steps means uncapped).
func get_current_step_bounds() -> Vector2i:
	var target: int = starting_step_target + completed_levels * step_target_modifier
	if target <= max_step_target:
		return Vector2i(target, target)
	return Vector2i(max_step_target, -1)


## Returns the target dead-end branch count for the current level.
func get_current_branch_count() -> int:
	return clampi(starting_branch_count + completed_levels * branch_count_modifier, 0, max_branch_count)


## Reverses one recorded move (used when an escaped zombie bumps into the puzzle side).
## Returns false and emits pushed_back_to_start if already at the beginning.
func knock_back_one_step() -> bool:
	if _move_history.is_empty():
		pushed_back_to_start.emit()
		return false

	var previous: Dictionary = _move_history.pop_back()
	var prev_player: Vector2i = previous["player_cell"]
	var prev_box: Vector2i = previous["box_cell"]
	player.move_to_cell(prev_player)
	upgrade_box.move_to_cell(prev_box)
	_update_player_occlusion(prev_player, prev_box)
	return true


func _start_new_run(regenerate_grid: bool) -> void:
	var target_cell_size: int = get_current_difficulty_cell_size()
	var step_bounds: Vector2i = get_current_step_bounds()
	var target_branches: int = get_current_branch_count()
	var needs_config: bool = (
		puzzle_grid.cell_size != target_cell_size
		or puzzle_grid.min_main_steps != step_bounds.x
		or puzzle_grid.max_main_steps != step_bounds.y
		or puzzle_grid.branch_count != target_branches
	)
	if needs_config or regenerate_grid:
		puzzle_grid.configure_difficulty(target_cell_size, step_bounds.x, step_bounds.y, target_branches)

	_sync_entities_to_grid()

	current_upgrade_tier = 1
	_last_checkpoint_step = 1
	_visited_branches.clear()
	_move_history.clear()
	var start_player: Vector2i = puzzle_grid.get_start_player_cell()
	var start_box: Vector2i = puzzle_grid.get_start_box_cell()
	player.set_grid_position(start_player)
	upgrade_box.reset_box(start_box)
	_update_player_occlusion(start_player, start_box)


func _sync_entities_to_grid() -> void:
	if camera != null:
		camera.position = Vector2(puzzle_grid.half_viewport_size) * 0.5

	var cfg: GridConfig = GridConfig.get_shared()
	var override_size: int = puzzle_grid.cell_size if puzzle_grid.cell_size != cfg.cell_size else 0
	player.grid_movement.cell_size_override = override_size
	player.grid_movement.grid_offset = puzzle_grid.grid_offset
	upgrade_box.grid_movement.cell_size_override = override_size
	upgrade_box.grid_movement.grid_offset = puzzle_grid.grid_offset

	if scale_entities_to_cell_size:
		var scale_factor: float = cfg.get_entity_scale_factor(puzzle_grid.cell_size)
		var entity_scale: Vector2 = Vector2(scale_factor, scale_factor)
		player.scale = entity_scale
		upgrade_box.scale = entity_scale
	else:
		player.scale = Vector2.ONE
		upgrade_box.scale = Vector2.ONE


func _reset_to_checkpoint() -> void:
	current_upgrade_tier = 1
	_visited_branches.clear()
	_move_history.clear()

	var box_step: int = clampi(_last_checkpoint_step, 1, puzzle_grid.main_path.size() - 1)
	var player_step: int = maxi(0, box_step - 1)
	var player_cell: Vector2i = puzzle_grid.main_path[player_step]
	var box_cell: Vector2i = puzzle_grid.main_path[box_step]
	player.set_grid_position(player_cell)
	upgrade_box.reset_box(box_cell)
	_update_player_occlusion(player_cell, box_cell)


func _on_player_move_requested(direction: Vector2i) -> void:
	if player.is_moving() or upgrade_box.is_moving():
		return

	var player_cell: Vector2i = player.get_grid_position()
	var box_cell: Vector2i = upgrade_box.get_grid_position()
	var target_box: Vector2i = box_cell + direction

	# Only moves off the connected AStar2D path are wrong moves.
	if not puzzle_grid.are_cells_connected(box_cell, target_box):
		upgrade_box.apply_damage(1)
		return

	var next_player: Vector2i
	var next_box: Vector2i

	if target_box == player_cell:
		# Backtracking: pull the box back onto player_cell and step player onto the tile behind.
		var behind_cell: Vector2i = _resolve_backtrack_player_cell(player_cell, box_cell)
		if behind_cell == Vector2i(-1, -1):
			# Already at the start of the path with no tile behind the player.
			upgrade_box.apply_damage(1)
			return
		next_player = behind_cell
		next_box = player_cell
	else:
		# Pushing forward or turning into a connected branch.
		_move_history.append({
			"player_cell": player_cell,
			"box_cell": box_cell,
		})
		next_player = box_cell
		next_box = target_box

	player.move_to_cell(next_player)
	upgrade_box.move_to_cell(next_box)
	_update_player_occlusion(next_player, next_box)
	_handle_post_move_events(next_box)


func _resolve_backtrack_player_cell(player_cell: Vector2i, box_cell: Vector2i) -> Vector2i:
	if not _move_history.is_empty():
		var last_state: Dictionary = _move_history[_move_history.size() - 1]
		if last_state["box_cell"] == player_cell:
			_move_history.pop_back()
			return last_state["player_cell"]
	return puzzle_grid.get_backtrack_cell_behind(player_cell, box_cell)


func _update_player_occlusion(player_cell: Vector2i, box_cell: Vector2i) -> void:
	player.set_occluding_box(player_cell == box_cell + Vector2i.DOWN)
	puzzle_grid.set_active_cells(player_cell, box_cell)


func _handle_post_move_events(new_box_cell: Vector2i) -> void:
	# Check if the box reached the tip of a dead-end branch for a bonus upgrade tier.
	var tip_branch: int = puzzle_grid.get_branch_at_tip(new_box_cell)
	if tip_branch != -1 and not _visited_branches.has(tip_branch):
		_visited_branches.append(tip_branch)
		current_upgrade_tier += 1
		branch_bonus_collected.emit(tip_branch, current_upgrade_tier)
		return

	# Check if the box reached a checkpoint on the main path.
	if puzzle_grid.is_checkpoint_cell(new_box_cell):
		var main_idx: int = puzzle_grid.get_main_path_index(new_box_cell)
		if main_idx > _last_checkpoint_step:
			_last_checkpoint_step = main_idx
			checkpoint_reached.emit(main_idx)

	# Check if the box reached the top-center door.
	if new_box_cell == puzzle_grid.get_door_cell():
		var delivered_tier: int = current_upgrade_tier
		completed_levels += 1
		var next_cell_size: int = get_current_difficulty_cell_size()
		upgrade_delivered.emit(delivered_tier)
		puzzle_level_completed.emit(completed_levels, next_cell_size)
		_start_new_run(true)


func _on_upgrade_box_destroyed() -> void:
	upgrade_lost.emit(_last_checkpoint_step)
	_reset_to_checkpoint()
