@tool
class_name PuzzleGrid
extends Node2D
## Dedicated puzzle grid scene backed by Godot's AStar2D graph.
## Procedurally builds a main path (bottom to top-center door), checkpoints, and dead-end branches,
## enabling O(1) connected-tile validation for the player and shortest-path queries for zombies.

## Optional per-run cell size override (0 = read directly from GridConfig.get_shared().cell_size).
var _cell_size_override: int = 0

## Active logical cell size in pixels (read directly from GridConfig unless overridden).
var cell_size: int:
	get:
		return _cell_size_override if _cell_size_override > 0 else GridConfig.get_shared().cell_size
	set(value):
		_cell_size_override = maxi(1, value) if value != GridConfig.get_shared().cell_size else 0
		regenerate()

## Playable interior width in cells (read directly from GridConfig).
var playable_columns: int:
	get:
		return GridConfig.get_shared().puzzle_playable_columns

## Playable interior height in cells (read directly from GridConfig).
var playable_rows: int:
	get:
		return GridConfig.get_shared().puzzle_playable_rows

## Outer border thickness in tiles all around the room (read directly from GridConfig).
var border_tiles: int:
	get:
		return GridConfig.get_shared().puzzle_border_tiles

## Height of the top wall housing the centered door in tiles (read directly from GridConfig).
var top_wall_rows: int:
	get:
		return GridConfig.get_shared().puzzle_top_wall_rows

@export_group("Path Generation")
## Deterministic seed for path generation. Set to 0 for a random path each run.
@export var path_seed: int = 0:
	set(value):
		path_seed = value
		regenerate()
## Click in the Inspector to roll a new preview seed in the editor.
@export var reroll_preview: bool = false:
	set(value):
		if value:
			path_seed = randi_range(1, 999999)
		reroll_preview = false
## Number of checkpoints spaced along the main path.
@export_range(0, 6, 1) var checkpoint_count: int = 2:
	set(value):
		checkpoint_count = value
		regenerate()
## Number of dead-end risk/reward branches sprouting off the main path.
@export_range(0, 6, 1) var branch_count: int = 2:
	set(value):
		branch_count = value
		regenerate()
## Minimum length (in cells) of each dead-end branch.
@export_range(1, 10, 1) var min_branch_length: int = 3:
	set(value):
		min_branch_length = mini(value, max_branch_length)
		regenerate()
## Maximum length (in cells) of each dead-end branch.
@export_range(1, 12, 1) var max_branch_length: int = 5:
	set(value):
		max_branch_length = maxi(value, min_branch_length)
		regenerate()
## Minimum number of steps along the main path to reach the door (0 = automatic).
@export_range(0, 200, 1) var min_main_steps: int = 16:
	set(value):
		min_main_steps = value
		if max_main_steps >= 0 and max_main_steps < min_main_steps:
			max_main_steps = min_main_steps
		regenerate()
## Maximum number of steps along the main path (-1 = uncapped).
@export_range(-1, 200, 1) var max_main_steps: int = 16:
	set(value):
		max_main_steps = value
		if max_main_steps >= 0 and max_main_steps < min_main_steps:
			min_main_steps = max_main_steps
		regenerate()

## Total grid width in cells (border + playable_columns + border).
var grid_columns: int = 13
## Total grid height in cells (border + top_wall_rows + playable_rows + border).
var grid_rows: int = 15
## Top-left pixel origin placing the puzzle room centered (or bottom-aligned if align_bottom is true).
var grid_offset: Vector2 = Vector2.ZERO
## Half-viewport dimensions from GridConfig / ProjectSettings (312x360 with 16px logical separator).
var half_viewport_size: Vector2i = Vector2i(312, 360)

## AStar2D navigation graph containing only valid path cells and their explicit corridor connections.
var astar: AStar2D = AStar2D.new()
## Ordered cells of the main path from bottom start to top-center door.
var main_path: Array[Vector2i] = []
## Indices along main_path that act as checkpoints.
var checkpoint_indices: Array[int] = []
## Dead-end branches: each entry is { "junction_index": int, "junction_cell": Vector2i, "cells": Array[Vector2i] }.
var branches: Array[Dictionary] = []
## Current player cell (used to highlight arrows around the active step).
var active_player_cell: Vector2i = Vector2i(-1, -1)
## Current box cell (used to highlight the next valid directional arrow(s)).
var active_box_cell: Vector2i = Vector2i(-1, -1)

var _has_upgrade_visual_state: bool = false
## Map of branch_index -> UpgradeItemData for branch tips that still hold an uncollected upgrade.
var _available_branch_items: Dictionary = {}
## Map of checkpoint main_path index -> Array[Color] of accent colors for upgrades locked on that checkpoint.
var _checkpoint_locked_colors: Dictionary = {}

const COLOR_OUTER_BG: Color = Color(0.04, 0.05, 0.08, 1.0)
const COLOR_BG_A: Color = Color(0.11, 0.13, 0.17, 1.0)
const COLOR_BG_B: Color = Color(0.13, 0.15, 0.20, 1.0)
const COLOR_WALL: Color = Color(0.06, 0.07, 0.10, 1.0)
const COLOR_TOP_WALL: Color = Color(0.14, 0.17, 0.23, 1.0)
const COLOR_TOP_WALL_TRIM: Color = Color(0.07, 0.09, 0.13, 1.0)
const COLOR_BORDER_TRIM: Color = Color(0.24, 0.29, 0.38, 0.65)
const COLOR_PATH_WALL: Color = Color(0.04, 0.05, 0.07, 1.0)
const COLOR_GRID_LINE: Color = Color(0.22, 0.26, 0.34, 0.35)
const COLOR_MAIN_PATH: Color = Color(0.23, 0.30, 0.42, 1.0)
const COLOR_BRANCH_PATH: Color = Color(0.36, 0.26, 0.44, 1.0)
const COLOR_BRANCH_TIP: Color = Color(0.92, 0.68, 0.22, 1.0)
const COLOR_CHECKPOINT: Color = Color(0.20, 0.68, 0.56, 1.0)
const COLOR_START: Color = Color(0.26, 0.52, 0.80, 1.0)
const COLOR_DOOR: Color = Color(0.88, 0.36, 0.28, 1.0)
const COLOR_ARROW: Color = Color(0.85, 0.92, 1.0, 0.45)
const COLOR_ARROW_ACTIVE: Color = Color(0.30, 1.0, 0.55, 1.0)
const COLOR_ARROW_BRANCH_ACTIVE: Color = Color(1.0, 0.85, 0.25, 1.0)
const COLOR_ARROW_STEPPED: Color = Color(0.45, 0.85, 1.0, 0.9)

const CARDINAL_DIRECTIONS: Array[Vector2i] = [
	Vector2i.UP,
	Vector2i.RIGHT,
	Vector2i.DOWN,
	Vector2i.LEFT,
]


func _ready() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(regenerate):
		cfg.changed.connect(regenerate)
	regenerate()


## Applies cell size, main-path step bounds, and branch count together and regenerates the grid once.
func configure_difficulty(
	new_cell_size: int,
	new_min_steps: int,
	new_max_steps: int,
	new_branch_count: int = -1
) -> void:
	cell_size = maxi(1, new_cell_size)
	min_main_steps = maxi(0, new_min_steps)
	max_main_steps = new_max_steps
	if new_branch_count >= 0:
		branch_count = new_branch_count
	regenerate()


## Returns the number of steps required to push the box from start to the door along the main path.
func get_main_path_step_count() -> int:
	return maxi(0, main_path.size() - 2)


## Generates a fresh main path, checkpoints, dead-end branches, and rebuilds the AStar2D graph.
func regenerate(override_seed: int = -1) -> void:
	_recalculate_grid_dimensions()

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	if override_seed > 0:
		rng.seed = override_seed
	elif path_seed > 0:
		rng.seed = path_seed
	elif Engine.is_editor_hint():
		# Keep a stable preview in the editor when path_seed is 0.
		rng.seed = 42
	else:
		rng.randomize()

	var occupied: Dictionary = {}
	main_path = _generate_main_path(rng, occupied)
	checkpoint_indices = _pick_checkpoints()
	branches = _generate_branches(rng, occupied)
	_rebuild_astar_graph()
	queue_redraw()


func _recalculate_grid_dimensions() -> void:
	half_viewport_size = GridConfig.get_shared().get_half_viewport_size()

	grid_columns = playable_columns + border_tiles * 2
	grid_rows = playable_rows + top_wall_rows + border_tiles * 2

	var total_w: int = grid_columns * cell_size
	var total_h: int = grid_rows * cell_size
	var extra_x: int = maxi(0, half_viewport_size.x - total_w)
	var extra_y: int = maxi(0, half_viewport_size.y - total_h)

	var offset_x: float = floorf(float(extra_x) * 0.5)
	var offset_y: float = floorf(float(extra_y) * 0.5)
	grid_offset = Vector2(offset_x, offset_y)


## Returns the inclusive playable interior bounds as Rect2i(min_x, min_y, width, height).
func get_playable_rect() -> Rect2i:
	return Rect2i(border_tiles, border_tiles + top_wall_rows, playable_columns, playable_rows)


## Updates the currently occupied player and box cells to highlight nearby directional arrows.
func set_active_cells(player_cell: Vector2i, box_cell: Vector2i) -> void:
	if active_player_cell == player_cell and active_box_cell == box_cell:
		return
	active_player_cell = player_cell
	active_box_cell = box_cell
	queue_redraw()


## Updates which branch tips still hold uncollected upgrades (branch_index -> UpgradeItemData)
## and which checkpoints hold locked upgrades (checkpoint_step -> Array[Color]).
func set_upgrade_visual_state(available_branch_items: Dictionary, checkpoint_locked_colors: Dictionary) -> void:
	_has_upgrade_visual_state = true
	_available_branch_items = available_branch_items.duplicate()
	_checkpoint_locked_colors = checkpoint_locked_colors.duplicate(true)
	queue_redraw()


## Converts a grid cell to a unique non-negative AStar2D point ID.
func cell_to_id(cell: Vector2i) -> int:
	return cell.y * grid_columns + cell.x


## Converts an AStar2D point ID back to its grid cell coordinate.
func id_to_cell(point_id: int) -> Vector2i:
	return Vector2i(point_id % grid_columns, floori(float(point_id) / float(grid_columns)))


## Converts a logical grid cell coordinate to its world-space center.
func cell_to_world(cell: Vector2i) -> Vector2:
	var half_cell: float = float(cell_size) * 0.5
	return grid_offset + Vector2(float(cell.x * cell_size) + half_cell, float(cell.y * cell_size) + half_cell)


## Returns true if the given cell exists on the puzzle path graph.
func is_path_cell(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.x >= grid_columns or cell.y < 0 or cell.y >= grid_rows:
		return false
	return astar.has_point(cell_to_id(cell))


## Returns true if two grid cells are directly connected by a path edge in AStar2D.
func are_cells_connected(from_cell: Vector2i, to_cell: Vector2i) -> bool:
	if not is_path_cell(from_cell) or not is_path_cell(to_cell):
		return false
	return astar.are_points_connected(cell_to_id(from_cell), cell_to_id(to_cell))


## Returns all path cells directly connected to the given cell.
func get_connected_neighbors(cell: Vector2i) -> Array[Vector2i]:
	var neighbors: Array[Vector2i] = []
	if not is_path_cell(cell):
		return neighbors
	var ids: PackedInt64Array = astar.get_point_connections(cell_to_id(cell))
	for point_id: int in ids:
		neighbors.append(id_to_cell(point_id))
	return neighbors


## Computes the shortest sequence of grid cells from from_cell to to_cell using AStar2D.
## Useful for zombies traversing the puzzle grid toward the player/box.
func find_cell_path(from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not is_path_cell(from_cell) or not is_path_cell(to_cell):
		return result
	var ids: PackedInt64Array = astar.get_id_path(cell_to_id(from_cell), cell_to_id(to_cell))
	for point_id: int in ids:
		result.append(id_to_cell(point_id))
	return result


## Returns the starting cell for the player (first cell on the main path).
func get_start_player_cell() -> Vector2i:
	if main_path.is_empty():
		return Vector2i(floori(float(grid_columns) * 0.5), grid_rows - 2)
	return main_path[0]


## Returns the starting cell for the upgrade box (1 cell ahead of the player).
func get_start_box_cell() -> Vector2i:
	if main_path.size() < 2:
		return get_start_player_cell() + Vector2i.UP
	return main_path[1]


## Returns the top-center door cell at the end of the main path.
func get_door_cell() -> Vector2i:
	if main_path.is_empty():
		return Vector2i(floori(float(grid_columns) * 0.5), 0)
	return main_path[main_path.size() - 1]


## Returns the index of cell in main_path, or -1 if it is not on the main path.
func get_main_path_index(cell: Vector2i) -> int:
	return main_path.find(cell)


## Returns true if the cell is a checkpoint on the main path.
func is_checkpoint_cell(cell: Vector2i) -> bool:
	var idx: int = get_main_path_index(cell)
	return idx != -1 and checkpoint_indices.has(idx)


## Removes a checkpoint from the main path (e.g. when destroyed by a PuzzleZombie) and redraws.
## Returns true if the checkpoint existed and was removed.
func remove_checkpoint(checkpoint_step: int) -> bool:
	if not checkpoint_indices.has(checkpoint_step):
		return false
	checkpoint_indices.erase(checkpoint_step)
	_checkpoint_locked_colors.erase(checkpoint_step)
	queue_redraw()
	return true


## Returns the branch index if cell is the dead-end tip of a branch, or -1 otherwise.
func get_branch_at_tip(cell: Vector2i) -> int:
	for i: int in range(branches.size()):
		var branch_cells: Array[Vector2i] = branches[i]["cells"]
		if not branch_cells.is_empty() and branch_cells[branch_cells.size() - 1] == cell:
			return i
	return -1


## Returns the next cell closer to the start behind player_cell (excluding box_cell),
## or Vector2i(-1, -1) if no backtrack tile exists behind the player.
func get_backtrack_cell_behind(player_cell: Vector2i, box_cell: Vector2i) -> Vector2i:
	var start_cell: Vector2i = get_start_player_cell()
	if player_cell == start_cell:
		return Vector2i(-1, -1)

	var path_to_start: Array[Vector2i] = find_cell_path(player_cell, start_cell)
	if path_to_start.size() >= 2 and path_to_start[1] != box_cell:
		return path_to_start[1]

	# Fallback to any connected neighbor other than box_cell.
	var neighbors: Array[Vector2i] = get_connected_neighbors(player_cell)
	for neighbor: Vector2i in neighbors:
		if neighbor != box_cell:
			return neighbor
	return Vector2i(-1, -1)


func _rebuild_astar_graph() -> void:
	astar.clear()

	for i: int in range(main_path.size()):
		var cell: Vector2i = main_path[i]
		var point_id: int = cell_to_id(cell)
		astar.add_point(point_id, Vector2(cell))
		if i > 0:
			var prev_id: int = cell_to_id(main_path[i - 1])
			astar.connect_points(prev_id, point_id, true)

	for branch: Dictionary in branches:
		var prev_id: int = cell_to_id(branch["junction_cell"])
		var branch_cells: Array[Vector2i] = branch["cells"]
		for cell: Vector2i in branch_cells:
			var point_id: int = cell_to_id(cell)
			if not astar.has_point(point_id):
				astar.add_point(point_id, Vector2(cell))
			astar.connect_points(prev_id, point_id, true)
			prev_id = point_id


func _draw() -> void:
	if cell_size <= 0:
		return

	var size_f: float = float(cell_size)
	var playable: Rect2i = get_playable_rect()
	var play_min_x: int = playable.position.x
	var play_max_x: int = playable.end.x - 1
	var play_min_y: int = playable.position.y
	var play_max_y: int = playable.end.y - 1

	# 0. Fill the full half-viewport backdrop (covers any top/side margin outside the room).
	draw_rect(Rect2(Vector2.ZERO, Vector2(half_viewport_size)), COLOR_OUTER_BG, true)

	# 1. Draw the outer 1-tile border, 2-tile top wall, and 10x10 playable floor.
	for row: int in range(grid_rows):
		for col: int in range(grid_columns):
			var rect: Rect2 = Rect2(
				grid_offset.x + float(col) * size_f,
				grid_offset.y + float(row) * size_f,
				size_f,
				size_f
			)
			var is_outer_border: bool = (
				col < border_tiles
				or col >= grid_columns - border_tiles
				or row < border_tiles
				or row >= grid_rows - border_tiles
			)
			var is_top_wall: bool = not is_outer_border and row < play_min_y
			if is_outer_border:
				draw_rect(rect, COLOR_WALL, true)
				draw_rect(rect, COLOR_BORDER_TRIM, false, 1.0)
			elif is_top_wall:
				draw_rect(rect, COLOR_TOP_WALL, true)
				draw_rect(rect, COLOR_TOP_WALL_TRIM, false, 1.0)
				# Subtle retro brick course seam across the 2-tile top wall.
				var mid_y: float = rect.position.y + floorf(size_f * 0.5)
				draw_line(
					Vector2(rect.position.x, mid_y),
					Vector2(rect.end.x, mid_y),
					COLOR_TOP_WALL_TRIM,
					1.0
				)
			else:
				var fill: Color = COLOR_BG_A if (col + row) % 2 == 0 else COLOR_BG_B
				draw_rect(rect, fill, true)
				draw_rect(rect, COLOR_GRID_LINE, false, 1.0)

	# 1b. Draw the tall 2-tile door frame centered in the top wall.
	var door_cell: Vector2i = get_door_cell()
	var door_top_row: int = border_tiles
	var door_rect: Rect2 = Rect2(
		grid_offset.x + float(door_cell.x) * size_f,
		grid_offset.y + float(door_top_row) * size_f,
		size_f,
		float(top_wall_rows) * size_f
	)
	var frame_pad: float = maxf(2.0, round(size_f * 0.08))
	draw_rect(door_rect, COLOR_PATH_WALL, true)
	draw_rect(door_rect.grow(-frame_pad), COLOR_DOOR.darkened(0.25), true)
	draw_rect(door_rect.grow(-frame_pad), COLOR_BORDER_TRIM, false, 1.5)
	var door_mid_x: float = door_rect.position.x + floorf(size_f * 0.5)
	draw_line(
		Vector2(door_mid_x, door_rect.position.y + frame_pad),
		Vector2(door_mid_x, door_rect.end.y - frame_pad),
		COLOR_PATH_WALL,
		2.0
	)

	# Unused bounds guard kept explicit for readability.
	if play_min_x > play_max_x or play_min_y > play_max_y:
		return

	# 2. Draw dead-end branch tile fills with open connected edges and dark mistake walls.
	for b_idx: int in range(branches.size()):
		var branch: Dictionary = branches[b_idx]
		var branch_cells: Array[Vector2i] = branch["cells"]
		var tip_item: UpgradeItemData = _available_branch_items.get(b_idx, null) as UpgradeItemData
		var has_upgrade: bool = (not _has_upgrade_visual_state) or (tip_item != null)
		for i: int in range(branch_cells.size()):
			var cell: Vector2i = branch_cells[i]
			var is_tip: bool = i == branch_cells.size() - 1
			var color: Color = COLOR_BRANCH_PATH
			if is_tip:
				if has_upgrade:
					color = tip_item.accent_color.darkened(0.25) if tip_item != null else COLOR_BRANCH_TIP
				else:
					color = COLOR_BRANCH_PATH.lightened(0.12)
			_draw_path_cell(cell, color, false)
			if is_tip and has_upgrade:
				_draw_branch_upgrade_badge(cell, tip_item)

	# 3. Draw main path, checkpoints, start, and top-center door tile fills.
	for i: int in range(main_path.size()):
		var cell: Vector2i = main_path[i]
		var color: Color = COLOR_MAIN_PATH
		var is_door: bool = i == main_path.size() - 1
		if i == 0:
			color = COLOR_START
		elif is_door:
			color = COLOR_DOOR
		elif checkpoint_indices.has(i):
			color = COLOR_CHECKPOINT
		_draw_path_cell(cell, color, is_door)
		if checkpoint_indices.has(i):
			var locked_colors: Array = _checkpoint_locked_colors.get(i, [])
			if not locked_colors.is_empty():
				var cp_center: Vector2 = cell_to_world(cell)
				var spacing: float = maxf(4.0, float(cell_size) * 0.2)
				var start_x: float = cp_center.x - float(locked_colors.size() - 1) * spacing * 0.5
				var pip_y: float = cp_center.y + float(cell_size) * 0.22
				for p: int in range(locked_colors.size()):
					var p_pos: Vector2 = Vector2(start_x + float(p) * spacing, pip_y)
					var pip_col: Color = locked_colors[p] as Color
					draw_circle(p_pos, 2.4, COLOR_PATH_WALL)
					draw_circle(p_pos, 1.8, pip_col)

	# 4. Draw all directional step arrows on top of the path tiles.
	for branch: Dictionary in branches:
		var branch_cells: Array[Vector2i] = branch["cells"]
		var prev_cell: Vector2i = branch["junction_cell"]
		for cell: Vector2i in branch_cells:
			_draw_step_arrow(prev_cell, cell, true)
			prev_cell = cell

	for i: int in range(main_path.size() - 1):
		_draw_step_arrow(main_path[i], main_path[i + 1], false)


func _draw_path_cell(cell: Vector2i, color: Color, open_top_exit: bool) -> void:
	var s: float = float(cell_size)
	var x: float = grid_offset.x + float(cell.x) * s
	var y: float = grid_offset.y + float(cell.y) * s
	var wall: float = maxf(2.0, round(s * 0.09))
	var inner: float = maxf(1.0, s - wall * 2.0)

	# Dark wall border on all sides by default (marks non-connected mistake edges).
	draw_rect(Rect2(x, y, s, s), COLOR_PATH_WALL, true)
	# Core tile fill.
	draw_rect(Rect2(x + wall, y + wall, inner, inner), color, true)

	# Extend full tile color flush to every connected entry/exit edge.
	if open_top_exit or are_cells_connected(cell, cell + Vector2i.UP):
		draw_rect(Rect2(x + wall, y, inner, wall), color, true)
	if are_cells_connected(cell, cell + Vector2i.DOWN):
		draw_rect(Rect2(x + wall, y + s - wall, inner, wall), color, true)
	if are_cells_connected(cell, cell + Vector2i.LEFT):
		draw_rect(Rect2(x, y + wall, wall, inner), color, true)
	if are_cells_connected(cell, cell + Vector2i.RIGHT):
		draw_rect(Rect2(x + s - wall, y + wall, wall, inner), color, true)


func _draw_branch_upgrade_badge(cell: Vector2i, item: UpgradeItemData) -> void:
	var center: Vector2 = cell_to_world(cell)
	var accent: Color = item.accent_color if item != null else COLOR_BRANCH_TIP
	var tag: String = item.short_tag if item != null else "?"
	var badge_w: float = maxf(20.0, float(cell_size) * 0.92)
	var badge_h: float = maxf(11.0, float(cell_size) * 0.46)
	var badge_rect: Rect2 = Rect2(center.x - badge_w * 0.5, center.y - badge_h * 0.5, badge_w, badge_h)
	draw_rect(badge_rect, Color(0.06, 0.08, 0.12, 0.92), true)
	draw_rect(badge_rect, accent, false, 1.2)
	var font: Font = ThemeDB.fallback_font
	if font != null:
		var font_size: int = maxi(7, int(round(float(cell_size) * 0.32)))
		draw_string(
			font,
			Vector2(badge_rect.position.x, center.y + float(font_size) * 0.36),
			tag,
			HORIZONTAL_ALIGNMENT_CENTER,
			badge_w,
			font_size,
			accent
		)


func _draw_step_arrow(from_cell: Vector2i, to_cell: Vector2i, is_branch: bool) -> void:
	var from_pos: Vector2 = cell_to_world(from_cell)
	var to_pos: Vector2 = cell_to_world(to_cell)
	var dir: Vector2 = (to_pos - from_pos).normalized()
	var mid: Vector2 = from_pos.lerp(to_pos, 0.5)
	var perp: Vector2 = Vector2(-dir.y, dir.x)

	var cell_scale: float = maxf(1.0, float(cell_size) / 32.0)
	var arrow_color: Color = COLOR_ARROW
	var line_width: float = 1.5 * cell_scale
	var scale_mult: float = cell_scale

	if from_cell == active_box_cell:
		arrow_color = COLOR_ARROW_BRANCH_ACTIVE if is_branch else COLOR_ARROW_ACTIVE
		line_width = 2.5 * cell_scale
		scale_mult = 1.25 * cell_scale
	elif from_cell == active_player_cell and to_cell == active_box_cell:
		arrow_color = COLOR_ARROW_STEPPED
		line_width = 2.0 * cell_scale

	var tip: Vector2 = mid + dir * (4.5 * scale_mult)
	var wing_a: Vector2 = mid - dir * (2.5 * scale_mult) + perp * (4.0 * scale_mult)
	var wing_b: Vector2 = mid - dir * (2.5 * scale_mult) - perp * (4.0 * scale_mult)
	draw_polyline(PackedVector2Array([wing_a, tip, wing_b]), arrow_color, line_width)


func _generate_main_path(rng: RandomNumberGenerator, occupied: Dictionary) -> Array[Vector2i]:
	var playable: Rect2i = get_playable_rect()
	var center_col: int = playable.position.x + floori(float(playable.size.x) * 0.5)
	var door_cell: Vector2i = Vector2i(center_col, playable.position.y - 1)
	var pre_door_cell: Vector2i = Vector2i(center_col, playable.position.y)
	var bottom_row: int = playable.end.y - 1

	var base_dy: int = (bottom_row - 1) - pre_door_cell.y
	var base_steps: int = base_dy + 1 # Includes pre_door -> door step.
	var exact_target: bool = min_main_steps > 0 and max_main_steps == min_main_steps

	# Adjust start column by 1 when an exact step target has opposite Manhattan parity.
	var start_col: int = center_col
	if exact_target and (min_main_steps - base_steps) % 2 != 0:
		start_col = center_col - 1 if center_col > playable.position.x + 1 else center_col + 1

	var start_cell: Vector2i = Vector2i(start_col, bottom_row)
	var box_start_cell: Vector2i = start_cell + Vector2i.UP

	# 1. Build shortest simple spine from start -> box_start -> pre_door -> door.
	var path: Array[Vector2i] = [start_cell, box_start_cell]
	occupied[start_cell] = true
	occupied[box_start_cell] = true

	var current: Vector2i = box_start_cell
	while current.y > pre_door_cell.y:
		current += Vector2i.UP
		path.append(current)
		occupied[current] = true

	while current.x != pre_door_cell.x:
		var step_x: int = 1 if current.x < pre_door_cell.x else -1
		current += Vector2i(step_x, 0)
		path.append(current)
		occupied[current] = true

	path.append(door_cell)
	occupied[door_cell] = true

	# 2. Choose the desired step count respecting min_main_steps and max_main_steps (-1 = uncapped).
	var current_steps: int = path.size() - 2
	var desired_steps: int = current_steps
	if min_main_steps > 0 and max_main_steps >= min_main_steps:
		desired_steps = rng.randi_range(min_main_steps, max_main_steps)
	elif min_main_steps > 0 and max_main_steps < 0:
		var min_bound: int = maxi(min_main_steps, current_steps)
		var bonus_cap: int = maxi(8, floori(float(grid_columns + grid_rows) * 0.5))
		desired_steps = rng.randi_range(min_bound, min_bound + bonus_cap)
	else:
		desired_steps = current_steps + rng.randi_range(4, maxi(6, grid_columns))

	# 3. Expand the path with random non-touching +2 step detours until desired_steps is reached.
	var guard: int = 0
	var max_guard: int = grid_columns * grid_rows
	while path.size() - 2 < desired_steps and guard < max_guard:
		guard += 1
		if not _try_expand_path_by_two(path, rng, occupied):
			break

	return path


func _try_expand_path_by_two(
	path: Array[Vector2i],
	rng: RandomNumberGenerator,
	occupied: Dictionary
) -> bool:
	# Candidate segments: indices 1 .. path.size() - 3 (keep start->box_start and pre_door->door fixed).
	var candidates: Array[Dictionary] = []
	for i: int in range(1, path.size() - 2):
		var a: Vector2i = path[i]
		var b: Vector2i = path[i + 1]
		var seg_dir: Vector2i = b - a
		var perps: Array[Vector2i] = [
			Vector2i(-seg_dir.y, seg_dir.x),
			Vector2i(seg_dir.y, -seg_dir.x),
		]
		for p: Vector2i in perps:
			var cand_c1: Vector2i = a + p
			var cand_c2: Vector2i = b + p
			if not _is_interior_cell(cand_c1) or not _is_interior_cell(cand_c2):
				continue
			if occupied.has(cand_c1) or occupied.has(cand_c2):
				continue
			if _count_occupied_neighbors(cand_c1, occupied) != 1 or _count_occupied_neighbors(cand_c2, occupied) != 1:
				continue
			candidates.append({
				"index": i,
				"c1": cand_c1,
				"c2": cand_c2,
			})

	if candidates.is_empty():
		return false

	var pick: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
	var insert_idx: int = pick["index"] + 1
	var chosen_c1: Vector2i = pick["c1"]
	var chosen_c2: Vector2i = pick["c2"]
	path.insert(insert_idx, chosen_c2)
	path.insert(insert_idx, chosen_c1)
	occupied[chosen_c1] = true
	occupied[chosen_c2] = true
	return true


func _pick_checkpoints() -> Array[int]:
	var result: Array[int] = []
	if checkpoint_count <= 0 or main_path.size() < 6:
		return result

	var usable_start: int = 3
	var usable_end: int = main_path.size() - 3
	var span: int = usable_end - usable_start
	if span <= 0:
		return result

	for i: int in range(checkpoint_count):
		var ratio: float = float(i + 1) / float(checkpoint_count + 1)
		var idx: int = usable_start + int(round(ratio * float(span)))
		if not result.has(idx):
			result.append(idx)
	return result


func _generate_branches(rng: RandomNumberGenerator, occupied: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if branch_count <= 0 or main_path.size() < 8:
		return result

	var candidate_indices: Array[int] = []
	for i: int in range(3, main_path.size() - 3):
		if not checkpoint_indices.has(i):
			candidate_indices.append(i)

	# Shuffle candidates deterministically using rng.
	for i: int in range(candidate_indices.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: int = candidate_indices[i]
		candidate_indices[i] = candidate_indices[j]
		candidate_indices[j] = tmp

	var used_junctions: Array[int] = []

	for idx: int in candidate_indices:
		if result.size() >= branch_count:
			break

		# Keep branches spaced apart along the main path.
		var too_close: bool = false
		for used_idx: int in used_junctions:
			if absi(used_idx - idx) < 4:
				too_close = true
				break
		if too_close:
			continue

		var junction_cell: Vector2i = main_path[idx]
		var target_len: int = rng.randi_range(min_branch_length, max_branch_length)
		var branch_cells: Array[Vector2i] = _try_grow_branch(junction_cell, target_len, rng, occupied)
		if branch_cells.size() >= min_branch_length:
			for c: Vector2i in branch_cells:
				occupied[c] = true
			used_junctions.append(idx)
			result.append({
				"junction_index": idx,
				"junction_cell": junction_cell,
				"cells": branch_cells,
			})

	return result


func _try_grow_branch(
	junction_cell: Vector2i,
	target_len: int,
	rng: RandomNumberGenerator,
	occupied: Dictionary
) -> Array[Vector2i]:
	var temp_occupied: Dictionary = occupied.duplicate()
	var branch_cells: Array[Vector2i] = []
	var current: Vector2i = junction_cell

	for _step: int in range(target_len):
		var dirs: Array[Vector2i] = []
		for d: Vector2i in CARDINAL_DIRECTIONS:
			var next_cell: Vector2i = current + d
			if not _is_interior_cell(next_cell) or temp_occupied.has(next_cell):
				continue
			# Only allow cells that touch the current cell and no other path cell.
			if _count_occupied_neighbors(next_cell, temp_occupied) == 1:
				dirs.append(d)

		if dirs.is_empty():
			break

		var chosen: Vector2i = dirs[rng.randi_range(0, dirs.size() - 1)]
		current += chosen
		branch_cells.append(current)
		temp_occupied[current] = true

	return branch_cells


func _is_interior_cell(cell: Vector2i) -> bool:
	var playable: Rect2i = get_playable_rect()
	return playable.has_point(cell)


func _count_occupied_neighbors(cell: Vector2i, occupied: Dictionary) -> int:
	var count: int = 0
	for d: Vector2i in CARDINAL_DIRECTIONS:
		if occupied.has(cell + d):
			count += 1
	return count
