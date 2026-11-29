@tool
class_name DefenseGrid
extends Node2D
## Procedurally generated tower-defense grid backed by AStar2D and rendered via TileMapLayer.
## Connects three top entry windows (top-left, top, top-right) in the upper third of the screen
## before winding dynamically down to the bottom-center exit with buildable tower clearance
## around all path corridors. Uses two 3x3-minimal autotile layers: ZombiePathLayer and TopPlatformLayer.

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
		if is_node_ready():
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
		if is_node_ready():
			regenerate()

@export_group("TileMap Layout")
## Vertical offset (in pixels) pushing the sunken zombie path layer below the top platform.
@export_range(0, 32, 1) var platform_elevation: int = 12:
	set(value):
		platform_elevation = value
		if is_node_ready():
			_sync_tilemap_transforms()
			grid_regenerated.emit()
## Number of columns reserved on the far left and far right of the bottom 2 walkable rows for upgrade deliveries.
@export_range(1, 6, 1) var staging_zone_columns: int = 4
## Terrain set index in the TileSet used by ZombiePathLayer (3x3 minimal autotile).
@export var path_terrain_set: int = 0:
	set(value):
		path_terrain_set = value
		if is_node_ready():
			_rebuild_tilemaps()
## Terrain index inside path_terrain_set used by ZombiePathLayer.
@export var path_terrain_id: int = 0:
	set(value):
		path_terrain_id = value
		if is_node_ready():
			_rebuild_tilemaps()
## Terrain set index in the TileSet used by TopPlatformLayer (3x3 minimal autotile).
@export var platform_terrain_set: int = 1:
	set(value):
		platform_terrain_set = value
		if is_node_ready():
			_rebuild_tilemaps()
## Terrain index inside platform_terrain_set used by TopPlatformLayer.
@export var platform_terrain_id: int = 0:
	set(value):
		platform_terrain_id = value
		if is_node_ready():
			_rebuild_tilemaps()

## Scene instantiated at each top zombie entry doorway.
@export var door_scene: PackedScene = preload("res://Entities/Defense/defense_door.tscn")

@onready var zombie_path_layer: TileMapLayer = $ZombiePathLayer
@onready var entry_doors_container: Node2D = $EntryDoors
@onready var top_platform_layer: TileMapLayer = $TopPlatformLayer
@onready var platform_ledge_layer: TileMapLayer = $PlatformLedgeLayer
@onready var exit_door: DefenseDoor = $ExitDoor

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
var _entry_doors: Array[DefenseDoor] = []
var _custom_staging_cells: Dictionary = {}
var _has_custom_staging_cells: bool = false


func _ready() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(regenerate):
		cfg.changed.connect(regenerate)
	regenerate()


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
	_rebuild_tilemaps()
	_rebuild_entry_doors()
	_sync_exit_door()
	grid_regenerated.emit()


## Returns the number of top entry points (3: top-left, top, top-right).
func get_entry_count() -> int:
	return entry_paths.size()


## Returns the DefenseDoor positioned at the given entry index (0 = top-left, 1 = top, 2 = top-right).
func get_entry_door(entry_index: int) -> DefenseDoor:
	if entry_index < 0 or entry_index >= _entry_doors.size():
		return null
	return _entry_doors[entry_index]


## Opens the DefenseDoor at the given entry index when a zombie spawns there.
func open_entry_door(entry_index: int) -> void:
	var door: DefenseDoor = get_entry_door(entry_index)
	if door != null:
		door.open()


## Returns the bottom-center ExitDoor instance.
func get_exit_door() -> DefenseDoor:
	return exit_door


## Opens the bottom-center ExitDoor.
func open_exit_door() -> void:
	if exit_door != null:
		exit_door.open()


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

	# Start inside the top doorway so zombies step out through the opening doors.
	curve.add_point(cell_to_world(first_cell) + Vector2(0.0, -float(cell_size)))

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


## Converts a logical grid cell coordinate to its world-space center on the logical grid.
func cell_to_world(cell: Vector2i) -> Vector2:
	var half_cell: float = float(cell_size) * 0.5
	return grid_offset + Vector2(float(cell.x * cell_size) + half_cell, float(cell.y * cell_size) + half_cell)


## Converts a buildable platform cell to its world-space center.
func buildable_cell_to_world(cell: Vector2i) -> Vector2:
	return cell_to_world(cell)


## Converts a sunken path cell to its visual floor world-space center (offset downward by platform_elevation).
func sunken_cell_to_world(cell: Vector2i) -> Vector2:
	return cell_to_world(cell) + Vector2(0.0, float(platform_elevation))


## Returns true if the given cell is one of the top zombie entry window cells.
func is_entry_cell(cell: Vector2i) -> bool:
	return entry_cells.has(cell)


## Registers explicit staging cells (typically provided by UpgradeZone instances in DefenseLevel)
## so turret placement blocking stays synchronized with zone positions and sizes.
func set_staging_cells(cells: Array[Vector2i]) -> void:
	_custom_staging_cells.clear()
	for cell: Vector2i in cells:
		_custom_staging_cells[cell] = true
	_has_custom_staging_cells = true


## Clears any custom staging cell overrides, falling back to staging_zone_columns math.
func clear_custom_staging_cells() -> void:
	_custom_staging_cells.clear()
	_has_custom_staging_cells = false


## Returns true if the given cell is inside a reserved upgrade staging zone (turrets cannot be placed here).
func is_staging_cell(cell: Vector2i) -> bool:
	if not is_buildable_cell(cell):
		return false
	if _has_custom_staging_cells:
		return _custom_staging_cells.has(cell)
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


## Returns all grid cells covered by a WxH footprint anchored at its top-left origin_cell.
func get_footprint_cells(origin_cell: Vector2i, footprint: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var w: int = maxi(1, footprint.x)
	var h: int = maxi(1, footprint.y)
	for dy: int in range(h):
		for dx: int in range(w):
			cells.append(origin_cell + Vector2i(dx, dy))
	return cells


## Converts a multi-cell footprint (top-left origin_cell + WxH size) to its world-space center.
func footprint_to_world(origin_cell: Vector2i, footprint: Vector2i) -> Vector2:
	var w: int = maxi(1, footprint.x)
	var h: int = maxi(1, footprint.y)
	var half_span: Vector2 = Vector2(float(w - 1) * float(cell_size) * 0.5, float(h - 1) * float(cell_size) * 0.5)
	return cell_to_world(origin_cell) + half_span


## Returns true if every cell in the footprint is a raised buildable platform cell.
func is_footprint_buildable(origin_cell: Vector2i, footprint: Vector2i) -> bool:
	for cell: Vector2i in get_footprint_cells(origin_cell, footprint):
		if not is_buildable_cell(cell):
			return false
	return true


## Returns true if every cell in the footprint is buildable and outside reserved upgrade staging zones.
func is_footprint_turret_buildable(origin_cell: Vector2i, footprint: Vector2i) -> bool:
	for cell: Vector2i in get_footprint_cells(origin_cell, footprint):
		if not is_turret_buildable_cell(cell):
			return false
	return true


## Picks the best top-left origin cell for a WxH footprint containing world_pos.
## Evaluates all candidate origins containing the player's cell sorted closest-center-first;
## when validator is provided, returns the closest candidate for which validator.call(origin) is true,
## falling back to the closest candidate overall if none pass.
func find_best_footprint_origin(world_pos: Vector2, footprint: Vector2i, validator: Callable = Callable()) -> Vector2i:
	var w: int = maxi(1, footprint.x)
	var h: int = maxi(1, footprint.y)
	var anchor: Vector2i = world_to_cell(world_pos)
	if w == 1 and h == 1:
		return anchor

	var candidates: Array[Vector2i] = []
	for dy: int in range(h):
		for dx: int in range(w):
			candidates.append(anchor - Vector2i(dx, dy))

	var fp: Vector2i = Vector2i(w, h)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da: float = world_pos.distance_squared_to(footprint_to_world(a, fp))
		var db: float = world_pos.distance_squared_to(footprint_to_world(b, fp))
		return da < db
	)

	if validator.is_valid():
		for cand: Vector2i in candidates:
			if bool(validator.call(cand)):
				return cand
	return candidates[0]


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


func _sync_tilemap_transforms() -> void:
	if zombie_path_layer == null or top_platform_layer == null:
		return

	var path_tile_px: float = float(zombie_path_layer.tile_set.tile_size.x) if zombie_path_layer.tile_set != null and zombie_path_layer.tile_set.tile_size.x > 0 else float(cell_size)
	var path_scale: float = float(cell_size) / maxf(1.0, path_tile_px)
	zombie_path_layer.position = grid_offset + Vector2(0.0, float(platform_elevation))
	zombie_path_layer.scale = Vector2(path_scale, path_scale)

	var plat_tile_px: float = float(top_platform_layer.tile_set.tile_size.x) if top_platform_layer.tile_set != null and top_platform_layer.tile_set.tile_size.x > 0 else float(cell_size)
	var plat_scale: float = float(cell_size) / maxf(1.0, plat_tile_px)
	top_platform_layer.position = grid_offset
	top_platform_layer.scale = Vector2(plat_scale, plat_scale)
	if platform_ledge_layer != null:
		platform_ledge_layer.position = grid_offset
		platform_ledge_layer.scale = Vector2(plat_scale, plat_scale)
		# Sort south-ledge platform tiles at their top edge (row * cell_size) so they occlude
		# sunken zombies/traps directly above them without ever clipping entities standing on them.
		platform_ledge_layer.y_sort_origin = -int(roundf(plat_tile_px * 0.5))


func _rebuild_tilemaps() -> void:
	if zombie_path_layer == null or top_platform_layer == null:
		return

	_sync_tilemap_transforms()
	zombie_path_layer.clear()
	top_platform_layer.clear()
	if platform_ledge_layer != null:
		platform_ledge_layer.clear()

	# 1. Populate ZombiePathLayer using Terrain Set 0 (3x3 minimal autotile).
	if zombie_path_layer.tile_set != null and path_terrain_set >= 0 and path_terrain_set < zombie_path_layer.tile_set.get_terrain_sets_count():
		var path_cells: Array[Vector2i] = []
		for cell_variant: Variant in _path_cell_set.keys():
			var cell: Vector2i = cell_variant
			if cell.y >= top_wall_rows:
				path_cells.append(cell)

		# Include 1-cell extensions above each entry and below the exit so those tiles autotile
		# with open top/bottom ends. Keep the top entry extension when platform_elevation > 0 so
		# it fills the recessed doorway gap below the top wall; erase the off-screen bottom extension.
		var temp_extensions: Array[Vector2i] = []
		for entry: Vector2i in entry_cells:
			var above_entry: Vector2i = entry + Vector2i.UP
			path_cells.append(above_entry)
			if platform_elevation <= 0:
				temp_extensions.append(above_entry)
		var below_exit: Vector2i = exit_cell + Vector2i.DOWN
		path_cells.append(below_exit)
		temp_extensions.append(below_exit)

		zombie_path_layer.set_cells_terrain_connect(path_cells, path_terrain_set, path_terrain_id, false)
		for ext_cell: Vector2i in temp_extensions:
			zombie_path_layer.erase_cell(ext_cell)

	# 2. Populate TopPlatformLayer using Terrain Set 1 (3x3 minimal autotile).
	if top_platform_layer.tile_set != null and platform_terrain_set >= 0 and platform_terrain_set < top_platform_layer.tile_set.get_terrain_sets_count():
		var platform_cells: Array[Vector2i] = []
		for row: int in range(top_wall_rows, grid_rows - 1):
			for col: int in range(grid_columns):
				var cell: Vector2i = Vector2i(col, row)
				if is_buildable_cell(cell):
					platform_cells.append(cell)
		top_platform_layer.set_cells_terrain_connect(platform_cells, platform_terrain_set, platform_terrain_id, false)

		# Copy only south-ledge tiles (platform cells directly below a sunken path cell) to the
		# Y-sorted PlatformLedgeLayer so zombies' feet tuck behind lower platforms while turrets,
		# players, and crates on platforms are never occluded by floor tiles below them.
		if platform_ledge_layer != null:
			for cell: Vector2i in platform_cells:
				if is_path_cell(cell + Vector2i.UP):
					var src_id: int = top_platform_layer.get_cell_source_id(cell)
					if src_id != -1:
						platform_ledge_layer.set_cell(
							cell,
							src_id,
							top_platform_layer.get_cell_atlas_coords(cell),
							top_platform_layer.get_cell_alternative_tile(cell)
						)


func _rebuild_entry_doors() -> void:
	_entry_doors.clear()
	if entry_doors_container == null:
		return

	for child: Node in entry_doors_container.get_children():
		entry_doors_container.remove_child(child)
		child.queue_free()

	if door_scene == null:
		return

	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor()
	var door_y: float = grid_offset.y + float(top_wall_rows * cell_size) - float(cell_size)
	for i: int in range(entry_cells.size()):
		var entry: Vector2i = entry_cells[i]
		var door: DefenseDoor = door_scene.instantiate() as DefenseDoor
		if door == null:
			continue
		door.name = "EntryDoor%d" % i
		door.position = Vector2(cell_to_world(entry).x, door_y)
		door.scale = Vector2(scale_factor, scale_factor)
		entry_doors_container.add_child(door)
		_entry_doors.append(door)


func _sync_exit_door() -> void:
	if exit_door == null:
		return
	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor()
	exit_door.position = cell_to_world(exit_cell)
	exit_door.scale = Vector2(scale_factor, scale_factor)
