@tool
class_name PuzzleGrid
extends Node2D
## Dedicated puzzle grid scene backed by Godot's AStar2D graph.
## Procedurally builds a main path (bottom to top-center door), checkpoints, and dead-end branches,
## enabling O(1) connected-tile validation for the player and shortest-path queries for zombies.

## Logical cell size in pixels (32x32 = 2x2 visual 16x16 tiles).
@export var cell_size: int = 32:
	set(value):
		cell_size = maxi(1, value)
		regenerate()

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

## Auto-calculated grid width in cells to fit half of the project viewport.
var grid_columns: int = 20
## Auto-calculated grid height in cells to fit half of the project viewport.
var grid_rows: int = 22
## Evenly distributed top-left pixel margin centering the grid within the half-viewport.
var grid_offset: Vector2 = Vector2.ZERO
## Half-viewport dimensions read from ProjectSettings (e.g., 640x720 for 1280x720).
var half_viewport_size: Vector2i = Vector2i(640, 720)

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

const COLOR_BG_A: Color = Color(0.11, 0.13, 0.17, 1.0)
const COLOR_BG_B: Color = Color(0.13, 0.15, 0.20, 1.0)
const COLOR_WALL: Color = Color(0.06, 0.07, 0.10, 1.0)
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
	var full_width: int = int(ProjectSettings.get_setting("display/window/size/viewport_width", 1280))
	var full_height: int = int(ProjectSettings.get_setting("display/window/size/viewport_height", 720))
	var half_width: int = floori(float(full_width) * 0.5)
	half_viewport_size = Vector2i(maxi(cell_size * 7, half_width), maxi(cell_size * 7, full_height))

	grid_columns = maxi(7, floori(float(half_viewport_size.x) / float(cell_size)))
	grid_rows = maxi(7, floori(float(half_viewport_size.y) / float(cell_size)))

	var extra_x: int = maxi(0, half_viewport_size.x - grid_columns * cell_size)
	var extra_y: int = maxi(0, half_viewport_size.y - grid_rows * cell_size)
	# Split any leftover pixels evenly to center the grid within the half-viewport.
	grid_offset = Vector2(floorf(float(extra_x) * 0.5), floorf(float(extra_y) * 0.5))


## Updates the currently occupied player and box cells to highlight nearby directional arrows.
func set_active_cells(player_cell: Vector2i, box_cell: Vector2i) -> void:
	if active_player_cell == player_cell and active_box_cell == box_cell:
		return
	active_player_cell = player_cell
	active_box_cell = box_cell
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

	# 1. Draw the centered grid and its perimeter walls.
	for row: int in range(grid_rows):
		for col: int in range(grid_columns):
			var rect: Rect2 = Rect2(
				grid_offset.x + float(col) * size_f,
				grid_offset.y + float(row) * size_f,
				size_f,
				size_f
			)
			var is_border: bool = col == 0 or col == grid_columns - 1 or row == 0 or row == grid_rows - 1
			var fill: Color
			if is_border:
				fill = COLOR_WALL
			elif (col + row) % 2 == 0:
				fill = COLOR_BG_A
			else:
				fill = COLOR_BG_B
			draw_rect(rect, fill, true)
			draw_rect(rect, COLOR_GRID_LINE, false, 1.0)

	# 2. Draw dead-end branch tile fills with open connected edges and dark mistake walls.
	for branch: Dictionary in branches:
		var branch_cells: Array[Vector2i] = branch["cells"]
		for i: int in range(branch_cells.size()):
			var cell: Vector2i = branch_cells[i]
			var is_tip: bool = i == branch_cells.size() - 1
			var color: Color = COLOR_BRANCH_TIP if is_tip else COLOR_BRANCH_PATH
			_draw_path_cell(cell, color, false)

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


func _draw_step_arrow(from_cell: Vector2i, to_cell: Vector2i, is_branch: bool) -> void:
	var from_pos: Vector2 = cell_to_world(from_cell)
	var to_pos: Vector2 = cell_to_world(to_cell)
	var dir: Vector2 = (to_pos - from_pos).normalized()
	var mid: Vector2 = from_pos.lerp(to_pos, 0.5)
	var perp: Vector2 = Vector2(-dir.y, dir.x)

	var arrow_color: Color = COLOR_ARROW
	var line_width: float = 1.5
	var scale_mult: float = 1.0

	if from_cell == active_box_cell:
		arrow_color = COLOR_ARROW_BRANCH_ACTIVE if is_branch else COLOR_ARROW_ACTIVE
		line_width = 2.5
		scale_mult = 1.25
	elif from_cell == active_player_cell and to_cell == active_box_cell:
		arrow_color = COLOR_ARROW_STEPPED
		line_width = 2.0

	var tip: Vector2 = mid + dir * (4.5 * scale_mult)
	var wing_a: Vector2 = mid - dir * (2.5 * scale_mult) + perp * (4.0 * scale_mult)
	var wing_b: Vector2 = mid - dir * (2.5 * scale_mult) - perp * (4.0 * scale_mult)
	draw_polyline(PackedVector2Array([wing_a, tip, wing_b]), arrow_color, line_width)


func _generate_main_path(rng: RandomNumberGenerator, occupied: Dictionary) -> Array[Vector2i]:
	var center_col: int = floori(float(grid_columns) * 0.5)
	var door_cell: Vector2i = Vector2i(center_col, 0)
	var pre_door_cell: Vector2i = Vector2i(center_col, 1)

	var base_dy: int = (grid_rows - 3) - 1
	var base_steps: int = base_dy + 1 # Includes pre_door -> door step.
	var exact_target: bool = min_main_steps > 0 and max_main_steps == min_main_steps

	# Adjust start column by 1 when an exact step target has opposite Manhattan parity.
	var start_col: int = center_col
	if exact_target and (min_main_steps - base_steps) % 2 != 0:
		start_col = center_col - 1 if center_col > 2 else center_col + 1

	var start_cell: Vector2i = Vector2i(start_col, grid_rows - 2)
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
	return cell.x >= 1 and cell.x <= grid_columns - 2 and cell.y >= 1 and cell.y <= grid_rows - 2


func _count_occupied_neighbors(cell: Vector2i, occupied: Dictionary) -> int:
	var count: int = 0
	for d: Vector2i in CARDINAL_DIRECTIONS:
		if occupied.has(cell + d):
			count += 1
	return count
