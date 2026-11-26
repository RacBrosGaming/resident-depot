@tool
class_name DefenseGrid
extends Node2D
## Procedurally generated tower-defense grid backed by AStar2D.
## Connects three top entry windows (top-left, top, top-right) in the upper third of the screen
## before winding dynamically down to the bottom-center exit with buildable tower clearance
## around all path corridors. Non-path cells render as 2.5D raised tower platforms.

## Emitted whenever the grid and dynamic paths are regenerated.
signal grid_regenerated()

## Logical cell size in pixels (read directly from GridConfig).
var cell_size: int:
	get:
		return GridConfig.get_shared().cell_size

## Height of the top wall housing the 3 zombie entry windows in tiles (read directly from GridConfig).
var top_wall_rows: int:
	get:
		return GridConfig.get_shared().defense_top_wall_rows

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
## Minimum empty buildable cells kept between non-adjacent path corridors and side walls.
@export_range(1, 4, 1) var min_clearance_cells: int = 1:
	set(value):
		min_clearance_cells = value
		regenerate()

@export_group("Raised Platform Visuals")
## Visual height (in pixels) of the raised buildable tower platforms above the sunken path.
@export_range(4, 32, 1) var platform_elevation: int = 13:
	set(value):
		platform_elevation = value
		_redraw_all()
## Number of columns reserved on the far left and far right of the bottom 2 walkable rows for upgrade deliveries.
@export_range(1, 6, 1) var staging_zone_columns: int = 4:
	set(value):
		staging_zone_columns = value
		_redraw_all()

## Auto-calculated grid width in cells to fit half of the project viewport (no side borders).
var grid_columns: int = 0
## Auto-calculated grid height in cells to fit half of the project viewport (includes top_wall_rows).
var grid_rows: int = 0
## Evenly distributed top-left pixel margin centering the grid within the half-viewport.
var grid_offset: Vector2 = Vector2.ZERO
## Half-viewport dimensions computed from GridConfig.
var half_viewport_size: Vector2i = Vector2i.ZERO

## AStar2D navigation graph containing all sunken path cells and their explicit corridor connections.
var astar: AStar2D = AStar2D.new()
## The 3 entry window cells: [top_left, top_center, top_right].
var entry_cells: Array[Vector2i] = []
## Complete cell sequences from each entry cell to the bottom-center exit cell.
var entry_paths: Array[Array] = []
## Bottom-center exit cell where zombies escape to the puzzle side.
var exit_cell: Vector2i = Vector2i.ZERO
## Row where the three top entries merge before the shared winding trunk begins.
var merge_row: int = 0
## Column on merge_row where the shared winding trunk departs downward.
var merge_col: int = 0

var _path_cell_set: Dictionary = {}
var _raised_container: Node2D = null
var _raised_row_nodes: Array[Node2D] = []
var _draw_raised_inline: bool = true

const COLOR_OUTER_BG: Color = Color(0.06, 0.07, 0.10, 1.0)
const COLOR_TOP_WALL: Color = Color(0.13, 0.16, 0.22, 1.0)
const COLOR_TOP_WALL_TRIM: Color = Color(0.07, 0.08, 0.12, 1.0)
const COLOR_PATH_WALL: Color = Color(0.04, 0.05, 0.07, 1.0)
const COLOR_PATH_FLOOR: Color = Color(0.21, 0.25, 0.32, 1.0)
const COLOR_PATH_INNER_GUIDE: Color = Color(0.29, 0.35, 0.45, 0.35)
const COLOR_ENTRY_WINDOW: Color = Color(0.26, 0.52, 0.80, 1.0)
const COLOR_EXIT_DOOR: Color = Color(0.88, 0.36, 0.28, 1.0)
const COLOR_DROP_SHADOW: Color = Color(0.02, 0.03, 0.05, 0.55)

const COLOR_PLATFORM_TOP_A: Color = Color(0.28, 0.33, 0.40, 1.0)
const COLOR_PLATFORM_TOP_B: Color = Color(0.25, 0.30, 0.37, 1.0)
const COLOR_PLATFORM_GRID: Color = Color(0.38, 0.45, 0.55, 0.28)
const COLOR_PLATFORM_RIM: Color = Color(0.48, 0.56, 0.68, 0.85)
const COLOR_STAGING_TOP_A: Color = Color(0.24, 0.23, 0.19, 1.0)
const COLOR_STAGING_TOP_B: Color = Color(0.21, 0.20, 0.16, 1.0)
const COLOR_STAGING_GRID: Color = Color(0.92, 0.72, 0.26, 0.32)
const COLOR_STAGING_BORDER: Color = Color(0.96, 0.74, 0.22, 0.88)
const COLOR_CLIFF_UPPER: Color = Color(0.16, 0.19, 0.25, 1.0)
const COLOR_CLIFF_LOWER: Color = Color(0.11, 0.13, 0.18, 1.0)
const COLOR_CLIFF_TRIM: Color = Color(0.06, 0.07, 0.10, 1.0)
const COLOR_SIDE_BEVEL: Color = Color(0.10, 0.12, 0.17, 1.0)


class _RaisedPlatformRow extends Node2D:
	var grid: DefenseGrid
	var row_index: int = 0

	func _draw() -> void:
		if grid != null:
			grid.draw_raised_row_on_canvas(self, row_index, -position.y)


func _ready() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(regenerate):
		cfg.changed.connect(regenerate)
	regenerate()


## Attaches a Y-sorted container node so each row of raised platforms sorts with moving entities.
func attach_raised_platform_container(container: Node2D) -> void:
	_raised_container = container
	_draw_raised_inline = (_raised_container == null)
	_rebuild_raised_row_nodes()
	_redraw_all()


## Generates a fresh dynamic defense path connecting top-left, top, and top-right to bottom-center.
func regenerate(override_seed: int = -1) -> void:
	_recalculate_grid_dimensions()

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	if override_seed > 0:
		rng.seed = override_seed
	elif path_seed > 0:
		rng.seed = path_seed
	elif Engine.is_editor_hint():
		rng.seed = 44
	else:
		rng.randomize()

	_generate_dynamic_paths(rng)
	_rebuild_astar_graph()
	_rebuild_raised_row_nodes()
	_redraw_all()
	grid_regenerated.emit()


## Returns the number of top entry points (3: top-left, top, top-right).
func get_entry_count() -> int:
	return entry_paths.size()


## Builds a Curve2D in world space for the given entry index (0 = top-left, 1 = top, 2 = top-right).
func build_curve_for_entry(entry_index: int) -> Curve2D:
	var curve: Curve2D = Curve2D.new()
	if entry_index < 0 or entry_index >= entry_paths.size():
		return curve

	var cells: Array = entry_paths[entry_index]
	if cells.is_empty():
		return curve

	var half_cell: float = float(cell_size) * 0.5
	var elev_offset: Vector2 = Vector2(0.0, float(platform_elevation))
	var first_cell: Vector2i = cells[0]
	var last_cell: Vector2i = cells[cells.size() - 1]

	# Start right at the bottom edge of the top wall (top border of the entry spawn cell).
	curve.add_point(cell_to_world(first_cell) + Vector2(0.0, -half_cell))

	# Add sunken-floor cell centers at corners (plus first/last cell centers) for crisp 90-degree turns.
	for i: int in range(cells.size()):
		var curr: Vector2i = cells[i]
		if i == 0 or i == cells.size() - 1:
			curve.add_point(cell_to_world(curr) + elev_offset)
		else:
			var prev: Vector2i = cells[i - 1]
			var next: Vector2i = cells[i + 1]
			if (curr - prev) != (next - curr):
				curve.add_point(cell_to_world(curr) + elev_offset)

	# End right at the bottom-center border of the exit cell.
	curve.add_point(cell_to_world(last_cell) + Vector2(0.0, half_cell + float(platform_elevation)))
	return curve


## Converts a grid cell to a unique non-negative AStar2D point ID.
func cell_to_id(cell: Vector2i) -> int:
	return cell.y * grid_columns + cell.x


## Converts a logical grid cell coordinate to its world-space center on the sunken floor.
func cell_to_world(cell: Vector2i) -> Vector2:
	var half_cell: float = float(cell_size) * 0.5
	return grid_offset + Vector2(float(cell.x * cell_size) + half_cell, float(cell.y * cell_size) + half_cell)


## Converts a buildable platform cell to its world-space center (raised platforms sit flush on the logical grid).
func buildable_cell_to_world(cell: Vector2i) -> Vector2:
	return cell_to_world(cell)


## Converts a sunken path cell to its visual floor world-space center (offset downward by platform_elevation).
func sunken_cell_to_world(cell: Vector2i) -> Vector2:
	return cell_to_world(cell) + Vector2(0.0, float(platform_elevation))


## Returns true if the given cell is one of the top zombie entry window cells.
func is_entry_cell(cell: Vector2i) -> bool:
	return entry_cells.has(cell)


## Returns true if the given cell is inside the reserved 4x2 far-left or far-right upgrade staging zones
## on the bottom 2 walkable rows (turrets cannot be placed here).
func is_staging_cell(cell: Vector2i) -> bool:
	if not is_buildable_cell(cell):
		return false
	var bottom_walkable_row: int = grid_rows - 2
	var min_staging_row: int = maxi(top_wall_rows, bottom_walkable_row - 1)
	if cell.y < min_staging_row or cell.y > bottom_walkable_row:
		return false
	var left_limit: int = mini(staging_zone_columns, exit_cell.x)
	var right_start: int = maxi(grid_columns - staging_zone_columns, exit_cell.x + 1)
	return cell.x < left_limit or cell.x >= right_start


## Returns true if a turret can be placed on this cell (buildable platform outside the upgrade staging zones).
func is_turret_buildable_cell(cell: Vector2i) -> bool:
	return is_buildable_cell(cell) and not is_staging_cell(cell)


## Returns all reserved 4x2 upgrade staging cells (far-left and far-right of the bottom 2 walkable rows),
## sorted by distance to the exit door so delivered upgrade boxes cluster near the door first.
func get_delivery_staging_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var bottom_walkable_row: int = grid_rows - 2
	var min_staging_row: int = maxi(top_wall_rows, bottom_walkable_row - 1)
	for row: int in range(bottom_walkable_row, min_staging_row - 1, -1):
		for col: int in range(grid_columns):
			var cand: Vector2i = Vector2i(col, row)
			if is_staging_cell(cand):
				cells.append(cand)

	var door: Vector2i = exit_cell
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da: int = (a.x - door.x) * (a.x - door.x) + (a.y - door.y) * (a.y - door.y)
		var db: int = (b.x - door.x) * (b.x - door.x) + (b.y - door.y) * (b.y - door.y)
		if da != db:
			return da < db
		if a.y != b.y:
			return a.y > b.y
		return a.x < b.x
	)
	return cells


## Converts a logical ground-plane world position to its grid cell coordinate.
func world_to_cell(world_pos: Vector2) -> Vector2i:
	var local: Vector2 = world_pos - grid_offset
	return Vector2i(
		floori(local.x / float(cell_size)),
		floori(local.y / float(cell_size))
	)


## Returns the world-space bounding Rect2 of the active logical grid.
func get_grid_world_rect() -> Rect2:
	return Rect2(grid_offset, Vector2(float(grid_columns * cell_size), float(grid_rows * cell_size)))


## Returns true if the cell is within grid bounds.
func is_valid_cell(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < grid_columns and cell.y >= 0 and cell.y < grid_rows


## Returns true if the given cell is part of the sunken zombie path.
func is_path_cell(cell: Vector2i) -> bool:
	return _path_cell_set.has(cell)


## Returns true if the given cell is a raised buildable tower cell (excludes the top wall and bottom cliff row).
func is_buildable_cell(cell: Vector2i) -> bool:
	return is_valid_cell(cell) and cell.y >= top_wall_rows and cell.y < grid_rows - 1 and not is_path_cell(cell)


## Returns true if the logical world position sits on a raised buildable platform cell within the visible walkable bounds.
func is_buildable_world_pos(world_pos: Vector2) -> bool:
	var half_cell: float = float(cell_size) * 0.5
	var bottom_margin: float = float(cell_size) * 0.25
	var max_y: float = grid_offset.y + float((grid_rows - 1) * cell_size) - bottom_margin
	if world_pos.x < half_cell or world_pos.x > float(half_viewport_size.x) - half_cell or world_pos.y < 0.0 or world_pos.y > max_y:
		return false
	return is_buildable_cell(world_to_cell(world_pos))


## Returns a guaranteed buildable platform cell near the middle of the defense arena for spawning.
func get_default_player_spawn_cell() -> Vector2i:
	var target: Vector2i = Vector2i(floori(float(grid_columns) * 0.5), floori(float(grid_rows) * 0.55))
	if is_buildable_cell(target):
		return target

	var max_radius: int = maxi(grid_columns, grid_rows)
	for r: int in range(1, max_radius):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var cand: Vector2i = target + Vector2i(dx, dy)
				if is_buildable_cell(cand):
					return cand
	return Vector2i.ZERO


## Traces forward from from_pos along move_dir across a sunken path gap to find a buildable landing spot.
## Returns { "can_jump": bool, "landing_pos": Vector2 }.
func find_jump_landing(
	from_pos: Vector2,
	move_dir: Vector2,
	probe_distance: float = 10.0,
	max_gap_cells: int = 2,
	landing_inset: float = 10.0
) -> Dictionary:
	if move_dir.is_zero_approx():
		return { "can_jump": false, "landing_pos": from_pos }

	var dir: Vector2 = move_dir.normalized()
	var probe_cell: Vector2i = world_to_cell(from_pos + dir * probe_distance)
	if not is_path_cell(probe_cell):
		return { "can_jump": false, "landing_pos": from_pos }

	var max_dist: float = float(cell_size * (max_gap_cells + 1)) + landing_inset
	var step_size: float = maxf(1.0, float(cell_size) / 6.0)
	var dist: float = probe_distance
	var crossed_path: bool = false

	while dist <= max_dist:
		var sample_pos: Vector2 = from_pos + dir * dist
		var sample_cell: Vector2i = world_to_cell(sample_pos)
		if not is_valid_cell(sample_cell):
			return { "can_jump": false, "landing_pos": from_pos }

		if is_path_cell(sample_cell):
			crossed_path = true
		elif crossed_path and is_buildable_cell(sample_cell):
			# Step slightly inward onto the landing platform so we don't immediately re-trigger a ledge.
			var inset_pos: Vector2 = sample_pos + dir * landing_inset
			var final_pos: Vector2 = inset_pos if is_buildable_world_pos(inset_pos) else cell_to_world(sample_cell)
			return { "can_jump": true, "landing_pos": final_pos }

		dist += step_size

	return { "can_jump": false, "landing_pos": from_pos }


## Returns true if two path cells are directly connected in the AStar2D corridor graph.
func are_cells_connected(from_cell: Vector2i, to_cell: Vector2i) -> bool:
	if not is_path_cell(from_cell) or not is_path_cell(to_cell):
		return false
	return astar.are_points_connected(cell_to_id(from_cell), cell_to_id(to_cell))


func _recalculate_grid_dimensions() -> void:
	half_viewport_size = GridConfig.get_shared().get_half_viewport_size()

	# Use ceil so the defense grid always fills the half-viewport edge-to-edge with no outer border.
	grid_columns = maxi(6, ceili(float(half_viewport_size.x) / float(cell_size)))
	grid_rows = maxi(top_wall_rows + 5, ceili(float(half_viewport_size.y) / float(cell_size)))

	var extra_x: int = half_viewport_size.x - grid_columns * cell_size
	var extra_y: int = half_viewport_size.y - grid_rows * cell_size
	grid_offset = Vector2(floorf(float(extra_x) * 0.5), floorf(float(extra_y) * 0.5))


func _generate_dynamic_paths(rng: RandomNumberGenerator) -> void:
	_path_cell_set.clear()
	entry_cells.clear()
	entry_paths.clear()

	var clearance: int = clampi(min_clearance_cells, 1, 4)
	var min_step: int = clearance + 1
	var min_x: int = clearance
	var max_x: int = grid_columns - 1 - clearance
	var center_col: int = floori(float(grid_columns) * 0.5)

	# Inset the 2 outer entry columns 1 cell closer to center while keeping at least min_step separation.
	var left_col: int = mini(min_x + 1, center_col - min_step)
	var right_col: int = maxi(max_x - 1, center_col + min_step)
	left_col = clampi(left_col, 1, center_col - 2)
	right_col = clampi(right_col, center_col + 2, grid_columns - 2)

	var entry_row: int = top_wall_rows
	entry_cells = [
		Vector2i(left_col, entry_row),
		Vector2i(center_col, entry_row),
		Vector2i(right_col, entry_row),
	]
	exit_cell = Vector2i(center_col, grid_rows - 1)

	# Always combine all three entry paths on the 3rd playable row below the top wall (row top_wall_rows + 2)
	# so the shared trunk has maximum vertical room to zig-zag down to the exit.
	var max_merge_row: int = maxi(top_wall_rows + clearance, grid_rows - (min_step * 2 + 2))
	merge_row = clampi(top_wall_rows + 2, top_wall_rows + clearance, max_merge_row)

	# Pick a dynamic departure column along the merge bar (left, center, or right zone).
	var left_zone_max: int = maxi(min_x, center_col - min_step)
	var right_zone_min: int = mini(max_x, center_col + min_step)
	var zone_pick: int = rng.randi_range(0, 2)
	if zone_pick == 0:
		merge_col = rng.randi_range(min_x, left_zone_max)
	elif zone_pick == 1:
		merge_col = center_col
	else:
		merge_col = rng.randi_range(right_zone_min, max_x)

	# Build the shared winding trunk from (merge_col, merge_row) down to exit_cell.
	var trunk_path: Array[Vector2i] = _build_winding_trunk(
		rng,
		Vector2i(merge_col, merge_row),
		exit_cell,
		min_x,
		max_x,
		center_col,
		min_step
	)

	# Assemble full cell sequences for each of the 3 top entries.
	for entry: Vector2i in entry_cells:
		var full_path: Array[Vector2i] = []
		_append_straight_segment(full_path, entry, Vector2i(entry.x, merge_row))
		_append_straight_segment(full_path, Vector2i(entry.x, merge_row), Vector2i(merge_col, merge_row))
		for i: int in range(1, trunk_path.size()):
			full_path.append(trunk_path[i])
		entry_paths.append(full_path)
		for cell: Vector2i in full_path:
			_path_cell_set[cell] = true


func _build_winding_trunk(
	rng: RandomNumberGenerator,
	start_cell: Vector2i,
	target_exit: Vector2i,
	min_x: int,
	max_x: int,
	center_col: int,
	min_step: int
) -> Array[Vector2i]:
	var trunk: Array[Vector2i] = [start_cell]
	# Reserve the bottom 2 walkable rows (target_exit.y - 2 and target_exit.y - 1) so only the
	# straight center exit lane crosses them, leaving both flanks open for turret box staging.
	var last_lane_max_y: int = mini(target_exit.y - min_step, target_exit.y - 3)

	# Choose switchback lane rows spaced by at least min_step (leaves >= clearance empty rows).
	var lane_rows: Array[int] = []
	var prev_y: int = start_cell.y
	while prev_y + min_step <= last_lane_max_y:
		var max_step: int = min_step + 1
		# Prefer min_step when taking min_step + 1 would prevent fitting at least 2 switchback lanes.
		if lane_rows.is_empty() and prev_y + max_step + min_step > last_lane_max_y:
			max_step = min_step
		var chosen_y: int = mini(last_lane_max_y, prev_y + rng.randi_range(min_step, max_step))
		lane_rows.append(chosen_y)
		prev_y = chosen_y

	if lane_rows.is_empty():
		lane_rows.append(mini(last_lane_max_y, start_cell.y + min_step))

	# Decide initial horizontal sweep direction based on merge_col so the first turn spans wide.
	var go_right: bool
	if start_cell.x < center_col:
		go_right = true
	elif start_cell.x > center_col:
		go_right = false
	else:
		go_right = rng.randi_range(0, 1) == 0

	var left_turn_max: int = maxi(min_x, center_col - min_step)
	var right_turn_min: int = mini(max_x, center_col + min_step)

	var current: Vector2i = start_cell
	for i: int in range(lane_rows.size()):
		var lane_y: int = lane_rows[i]
		# Step vertically down to this switchback lane.
		var vertical_end: Vector2i = Vector2i(current.x, lane_y)
		_append_straight_segment(trunk, current, vertical_end)
		current = vertical_end

		var is_last_lane: bool = (i == lane_rows.size() - 1)
		var target_x: int
		if is_last_lane:
			target_x = center_col
		elif go_right:
			target_x = rng.randi_range(right_turn_min, max_x)
			go_right = false
		else:
			target_x = rng.randi_range(min_x, left_turn_max)
			go_right = true

		var horizontal_end: Vector2i = Vector2i(target_x, lane_y)
		_append_straight_segment(trunk, current, horizontal_end)
		current = horizontal_end

	# Final vertical descent straight into the bottom-center exit.
	_append_straight_segment(trunk, current, target_exit)
	return trunk


func _append_straight_segment(path: Array[Vector2i], from_cell: Vector2i, to_cell: Vector2i) -> void:
	if path.is_empty():
		path.append(from_cell)
	elif path[path.size() - 1] != from_cell:
		path.append(from_cell)

	var current: Vector2i = from_cell
	while current != to_cell:
		var step: Vector2i = Vector2i(signi(to_cell.x - current.x), signi(to_cell.y - current.y))
		current += step
		path.append(current)


func _rebuild_astar_graph() -> void:
	astar.clear()
	for path_variant: Variant in entry_paths:
		var cells: Array = path_variant
		for i: int in range(cells.size()):
			var cell: Vector2i = cells[i]
			var point_id: int = cell_to_id(cell)
			if not astar.has_point(point_id):
				astar.add_point(point_id, Vector2(cell))
			if i > 0:
				var prev_id: int = cell_to_id(cells[i - 1])
				if not astar.are_points_connected(prev_id, point_id):
					astar.connect_points(prev_id, point_id, true)


func _rebuild_raised_row_nodes() -> void:
	for row_node: Node2D in _raised_row_nodes:
		if is_instance_valid(row_node):
			row_node.queue_free()
	_raised_row_nodes.clear()

	if _raised_container == null:
		return

	var size_f: float = float(cell_size)
	for row: int in range(grid_rows):
		var row_node: _RaisedPlatformRow = _RaisedPlatformRow.new()
		row_node.name = "RaisedRow_%02d" % row
		row_node.grid = self
		row_node.row_index = row
		# Align each row's Y-sort baseline with the bottom of its raised top surface so sunken zombies
		# north of the row tuck behind the raised wall while zombies south of the row render in front of the cliff.
		row_node.position = Vector2(0.0, grid_offset.y + float(row + 1) * size_f)
		_raised_container.add_child(row_node)
		_raised_row_nodes.append(row_node)


func _redraw_all() -> void:
	queue_redraw()
	for row_node: Node2D in _raised_row_nodes:
		if is_instance_valid(row_node):
			row_node.queue_redraw()


func _draw() -> void:
	if cell_size <= 0:
		return

	# Fill full half-viewport backdrop (covers top/bottom margins outside centered grid).
	draw_rect(Rect2(Vector2.ZERO, Vector2(half_viewport_size)), COLOR_OUTER_BG, true)

	# Draw the top wall placeholder (no side/bottom borders).
	_draw_top_window_wall()

	# Draw all sunken path cells recessed downward by platform_elevation (flush with top wall at entry spawns).
	for cell_variant: Variant in _path_cell_set.keys():
		var cell: Vector2i = cell_variant
		if cell.y < top_wall_rows:
			continue
		var color: Color = COLOR_PATH_FLOOR
		var open_top: bool = false
		var open_bottom: bool = false
		if entry_cells.has(cell):
			color = COLOR_ENTRY_WINDOW
			open_top = true
		elif cell == exit_cell:
			color = COLOR_EXIT_DOOR
			open_bottom = true
		_draw_sunken_path_cell(cell, color, open_top, open_bottom)

	# When previewing DefenseGrid standalone (no external Y-sorted container), draw raised rows inline.
	if _draw_raised_inline:
		for row: int in range(grid_rows):
			draw_raised_row_on_canvas(self, row, 0.0)


func _draw_top_window_wall() -> void:
	if top_wall_rows <= 0:
		return
	var s: float = float(cell_size)
	var wall_rect: Rect2 = Rect2(
		grid_offset.x,
		grid_offset.y,
		float(grid_columns) * s,
		float(top_wall_rows) * s
	)
	draw_rect(wall_rect, COLOR_TOP_WALL, true)

	# Subtle brick/panel courses across the top wall (placeholder for a static top-wall image).
	for row: int in range(top_wall_rows):
		var y: float = grid_offset.y + float(row) * s
		draw_line(
			Vector2(wall_rect.position.x, y + s),
			Vector2(wall_rect.end.x, y + s),
			COLOR_TOP_WALL_TRIM,
			1.5
		)
		for col: int in range(grid_columns):
			var x: float = grid_offset.x + float(col) * s
			draw_line(Vector2(x, y), Vector2(x, y + s), COLOR_TOP_WALL_TRIM, 1.0)


func _draw_sunken_path_cell(cell: Vector2i, color: Color, open_top: bool, open_bottom: bool) -> void:
	var s: float = float(cell_size)
	var elev: float = float(platform_elevation)
	var x: float = grid_offset.x + float(cell.x) * s
	var y: float = grid_offset.y + float(cell.y) * s + elev
	var wall: float = maxf(2.0, round(s * 0.11))
	var inner: float = maxf(1.0, s - wall * 2.0)

	# Entry spawn cells extend upward flush against the bottom of the top wall.
	if open_top:
		var top_y: float = grid_offset.y + float(cell.y) * s
		draw_rect(Rect2(x, top_y, s, elev), COLOR_PATH_WALL, true)
		draw_rect(Rect2(x + wall, top_y, inner, elev), color, true)

	# Dark recessed side walls on non-connected edges (matching PuzzleGrid style).
	draw_rect(Rect2(x, y, s, s), COLOR_PATH_WALL, true)
	draw_rect(Rect2(x + wall, y + wall, inner, inner), color, true)

	# Extend full path floor color flush to every connected neighbor edge.
	if open_top or are_cells_connected(cell, cell + Vector2i.UP):
		draw_rect(Rect2(x + wall, y, inner, wall), color, true)
	if open_bottom or are_cells_connected(cell, cell + Vector2i.DOWN):
		draw_rect(Rect2(x + wall, y + s - wall, inner, wall), color, true)
	if are_cells_connected(cell, cell + Vector2i.LEFT):
		draw_rect(Rect2(x, y + wall, wall, inner), color, true)
	if are_cells_connected(cell, cell + Vector2i.RIGHT):
		draw_rect(Rect2(x + s - wall, y + wall, wall, inner), color, true)

	# Subtle center track line to emphasize path flow.
	var guide_size: float = maxf(2.0, round(s * 0.14))
	var guide_offset: float = (s - guide_size) * 0.5
	draw_rect(Rect2(x + guide_offset, y + guide_offset, guide_size, guide_size), COLOR_PATH_INNER_GUIDE, true)

	# Cast a soft drop shadow onto the north edge of a path cell when a raised platform sits directly above it.
	if is_buildable_cell(cell + Vector2i.UP):
		var shadow_h: float = minf(s * 0.25, maxf(5.0, elev * 0.35))
		draw_rect(Rect2(x, y, s, shadow_h), COLOR_DROP_SHADOW, true)


## Draws all raised buildable tower cells in the given row onto the target CanvasItem.
func draw_raised_row_on_canvas(canvas: CanvasItem, row: int, y_offset: float) -> void:
	var s: float = float(cell_size)
	var elev: float = float(platform_elevation)
	var top_y: float = grid_offset.y + float(row) * s + y_offset

	for col: int in range(grid_columns):
		var cell: Vector2i = Vector2i(col, row)
		if not is_buildable_cell(cell):
			continue

		var x: float = grid_offset.x + float(col) * s
		var top_rect: Rect2 = Rect2(x, top_y, s, s)

		# 1. Raised buildable top surface (distinct amber loading-bay look for reserved upgrade staging zones).
		var is_staging: bool = is_staging_cell(cell)
		var top_color: Color
		if is_staging:
			top_color = COLOR_STAGING_TOP_A if (col + row) % 2 == 0 else COLOR_STAGING_TOP_B
		else:
			top_color = COLOR_PLATFORM_TOP_A if (col + row) % 2 == 0 else COLOR_PLATFORM_TOP_B
		canvas.draw_rect(top_rect, top_color, true)
		canvas.draw_rect(top_rect, COLOR_STAGING_GRID if is_staging else COLOR_PLATFORM_GRID, false, 1.0)
		if is_staging:
			var pad: float = maxf(2.0, round(s * 0.12))
			canvas.draw_rect(top_rect.grow(-pad), COLOR_STAGING_GRID, false, 1.0)
			# Crisp perimeter border around the outer edges of each 4x2 upgrade staging zone.
			var border_w: float = 2.0
			if not is_staging_cell(cell + Vector2i.UP):
				canvas.draw_line(Vector2(x, top_y + 1.0), Vector2(x + s, top_y + 1.0), COLOR_STAGING_BORDER, border_w)
			if not is_staging_cell(cell + Vector2i.DOWN):
				canvas.draw_line(Vector2(x, top_y + s - 1.0), Vector2(x + s, top_y + s - 1.0), COLOR_STAGING_BORDER, border_w)
			if not is_staging_cell(cell + Vector2i.LEFT):
				canvas.draw_line(Vector2(x + 1.0, top_y), Vector2(x + 1.0, top_y + s), COLOR_STAGING_BORDER, border_w)
			if not is_staging_cell(cell + Vector2i.RIGHT):
				canvas.draw_line(Vector2(x + s - 1.0, top_y), Vector2(x + s - 1.0, top_y + s), COLOR_STAGING_BORDER, border_w)

		# 2. Darkened side bevels where the raised platform borders a vertical sunken path.
		var path_left: bool = is_path_cell(cell + Vector2i.LEFT)
		var path_right: bool = is_path_cell(cell + Vector2i.RIGHT)
		var path_up: bool = is_path_cell(cell + Vector2i.UP)
		var path_down: bool = is_path_cell(cell + Vector2i.DOWN) or row == grid_rows - 2

		var bevel_w: float = maxf(3.0, round(s * 0.08))
		var rim_w: float = maxf(1.5, round(s * 0.04))
		var rim_h: float = maxf(2.0, round(s * 0.05))
		if path_left:
			canvas.draw_rect(Rect2(x, top_y, bevel_w, s), COLOR_SIDE_BEVEL, true)
			canvas.draw_rect(Rect2(x + bevel_w, top_y, rim_w, s), COLOR_PLATFORM_RIM, true)
		if path_right:
			canvas.draw_rect(Rect2(x + s - bevel_w, top_y, bevel_w, s), COLOR_SIDE_BEVEL, true)
			canvas.draw_rect(Rect2(x + s - bevel_w - rim_w, top_y, rim_w, s), COLOR_PLATFORM_RIM, true)
		if path_up:
			canvas.draw_rect(Rect2(x, top_y, s, rim_h), COLOR_PLATFORM_RIM, true)

		# 3. Tall south cliff face whenever the cell below is a sunken path (or bottom edge).
		if path_down:
			var cliff_top: float = top_y + s
			var upper_h: float = floorf(elev * 0.55)
			var lower_h: float = elev - upper_h
			canvas.draw_rect(Rect2(x, cliff_top, s, upper_h), COLOR_CLIFF_UPPER, true)
			canvas.draw_rect(Rect2(x, cliff_top + upper_h, s, lower_h), COLOR_CLIFF_LOWER, true)
			# Crisp top rim highlight and dark base trim.
			canvas.draw_rect(Rect2(x, cliff_top, s, rim_h), COLOR_PLATFORM_RIM, true)
			canvas.draw_rect(Rect2(x, cliff_top + elev - rim_h, s, rim_h), COLOR_CLIFF_TRIM, true)
			# Subtle vertical stone panel seams along the cliff face.
			var mid_x: float = x + floorf(s * 0.5)
			canvas.draw_line(
				Vector2(mid_x, cliff_top + rim_h),
				Vector2(mid_x, cliff_top + elev - rim_h),
				COLOR_CLIFF_TRIM,
				1.5
			)
			if path_left:
				canvas.draw_rect(Rect2(x, cliff_top, bevel_w, elev), COLOR_CLIFF_TRIM, true)
			if path_right:
				canvas.draw_rect(Rect2(x + s - bevel_w, cliff_top, bevel_w, elev), COLOR_CLIFF_TRIM, true)
