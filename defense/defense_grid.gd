@tool
class_name DefenseGrid
extends Node2D
## Procedurally generated tower-defense grid rendered via TileMapLayer.
## Connects three top entry windows (top-left, top, top-right) in the upper third of the screen
## before winding dynamically down to the bottom-center ExitDoor with buildable tower clearance.
## TopPlatformLayer provides native TileSet edge collision for DefensePlayer (CharacterBody2D).

## Emitted whenever the grid and dynamic paths are regenerated.
signal grid_regenerated()

const DEFAULT_STAGING_COLUMNS: int = 4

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

@onready var background_layer: TileMapLayer = $Background
@onready var zombie_path_layer: TileMapLayer = $ZombiePathLayer
@onready var entry_doors_container: Node2D = $EntryDoors
@onready var top_platform_layer: TileMapLayer = $TopPlatformLayer
@onready var platform_ledge_layer: TileMapLayer = $PlatformLedgeLayer
@onready var exit_door: ExitDoor = $ExitDoor

## Auto-calculated grid width in cells to fit half of the project viewport (no side borders).
var grid_columns: int = 0
## Auto-calculated grid height in cells to fit half of the project viewport (includes top_wall_rows).
var grid_rows: int = 0
## Evenly distributed top-left pixel margin centering the grid within the half-viewport.
var grid_offset: Vector2 = Vector2.ZERO
## Half-viewport dimensions computed from GridConfig.
var half_viewport_size: Vector2i = Vector2i.ZERO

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
var _entry_doors: Array[Door] = []
var _custom_staging_cells: Dictionary = {}
var _has_custom_staging_cells: bool = false


func _ready() -> void:
	_cache_entry_doors()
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
	_rebuild_tilemaps()
	_sync_entry_doors()
	_sync_exit_door()
	grid_regenerated.emit()


## Returns the number of top entry points (3: top-left, top, top-right).
func get_entry_count() -> int:
	return entry_paths.size()


## Returns the Door positioned at the given entry index (0 = top-left, 1 = top, 2 = top-right).
func get_entry_door(entry_index: int) -> Door:
	if entry_index < 0 or entry_index >= _entry_doors.size():
		return null
	return _entry_doors[entry_index]


## Opens the Door at the given entry index when a zombie spawns there.
func open_entry_door(entry_index: int) -> void:
	var door: Door = get_entry_door(entry_index)
	if door != null:
		door.open()


## Returns the bottom-center ExitDoor instance.
func get_exit_door() -> ExitDoor:
	return exit_door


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

	curve.add_point(cell_to_world(first_cell) + Vector2(0.0, -float(cell_size)))
	for i: int in range(cells.size()):
		var curr: Vector2i = cells[i]
		if i == 0 or i == cells.size() - 1:
			curve.add_point(cell_to_world(curr) + elev_offset)
		else:
			var prev: Vector2i = cells[i - 1]
			var next: Vector2i = cells[i + 1]
			if (curr - prev) != (next - curr):
				curve.add_point(cell_to_world(curr) + elev_offset)

	curve.add_point(cell_to_world(last_cell) + Vector2(0.0, half_cell + float(platform_elevation)))
	return curve


## Converts a logical grid cell coordinate to its world-space center on the logical grid.
func cell_to_world(cell: Vector2i) -> Vector2:
	var half_cell: float = float(cell_size) * 0.5
	return grid_offset + Vector2(float(cell.x * cell_size) + half_cell, float(cell.y * cell_size) + half_cell)


## Converts a sunken path cell to its visual floor world-space center (offset downward by platform_elevation).
func sunken_cell_to_world(cell: Vector2i) -> Vector2:
	return cell_to_world(cell) + Vector2(0.0, float(platform_elevation))


## Returns true if the given cell is one of the top zombie entry window cells.
func is_entry_cell(cell: Vector2i) -> bool:
	return entry_cells.has(cell)


## Registers explicit staging cells (from UpgradeZone instances) so towers cannot be placed inside bays.
func set_staging_cells(cells: Array[Vector2i]) -> void:
	_custom_staging_cells.clear()
	for cell: Vector2i in cells:
		_custom_staging_cells[cell] = true
	_has_custom_staging_cells = true


## Returns true if the given cell is inside a reserved upgrade staging zone.
func is_staging_cell(cell: Vector2i) -> bool:
	if not is_buildable_cell(cell):
		return false
	if _has_custom_staging_cells:
		return _custom_staging_cells.has(cell)
	var bottom_walkable_row: int = grid_rows - 2
	var min_staging_row: int = maxi(top_wall_rows, bottom_walkable_row - 1)
	if cell.y < min_staging_row or cell.y > bottom_walkable_row:
		return false
	var left_limit: int = mini(DEFAULT_STAGING_COLUMNS, exit_cell.x)
	var right_start: int = maxi(grid_columns - DEFAULT_STAGING_COLUMNS, exit_cell.x + 1)
	return cell.x < left_limit or cell.x >= right_start


## Returns true if a tower can be placed on this cell (buildable platform outside upgrade staging zones).
func is_tower_buildable_cell(cell: Vector2i) -> bool:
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


## Picks the best top-left origin cell for a WxH footprint containing world_pos.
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


## Converts a logical ground-plane world position to its grid cell coordinate.
func world_to_cell(world_pos: Vector2) -> Vector2i:
	var local: Vector2 = world_pos - grid_offset
	return Vector2i(
		floori(local.x / float(cell_size)),
		floori(local.y / float(cell_size))
	)


## Returns true if the cell is within grid bounds.
func is_valid_cell(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < grid_columns and cell.y >= 0 and cell.y < grid_rows


## Returns true if the given cell is part of the sunken zombie path.
func is_path_cell(cell: Vector2i) -> bool:
	return _path_cell_set.has(cell)


## Returns true if the given cell is a raised buildable tower cell (excludes top wall and bottom cliff row).
func is_buildable_cell(cell: Vector2i) -> bool:
	return is_valid_cell(cell) and cell.y >= top_wall_rows and cell.y < grid_rows - 1 and not is_path_cell(cell)


## Returns true if the logical world position sits on a raised buildable platform cell within visible bounds.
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
	var axis_scale: float = 1.0 / maxf(absf(dir.x), absf(dir.y))
	var probe_cell: Vector2i = world_to_cell(from_pos + dir * probe_distance)
	if not is_path_cell(probe_cell):
		return { "can_jump": false, "landing_pos": from_pos }

	var max_dist: float = float(cell_size * (max_gap_cells + 1)) * axis_scale + landing_inset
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
			var inset_pos: Vector2 = sample_pos + dir * landing_inset
			var final_pos: Vector2 = inset_pos if is_buildable_world_pos(inset_pos) else cell_to_world(sample_cell)
			final_pos = _clamp_pos_inside_platform_walls(final_pos)
			return { "can_jump": true, "landing_pos": final_pos }

		dist += step_size

	return { "can_jump": false, "landing_pos": from_pos }


func _clamp_pos_inside_platform_walls(world_pos: Vector2) -> Vector2:
	var cell: Vector2i = world_to_cell(world_pos)
	if not is_buildable_cell(cell):
		return world_pos
	var center: Vector2 = cell_to_world(cell)
	var half_cell: float = float(cell_size) * 0.5
	# Keep landing clear of TopPlatformLayer's 2px edge walls + player foot radius (7px).
	var wall_clearance: float = 9.5 * GridConfig.get_shared().get_entity_scale_factor()
	var max_offset: float = maxf(0.0, half_cell - wall_clearance)
	var clamped: Vector2 = world_pos
	if not is_buildable_cell(cell + Vector2i.LEFT):
		clamped.x = maxf(clamped.x, center.x - max_offset)
	if not is_buildable_cell(cell + Vector2i.RIGHT):
		clamped.x = minf(clamped.x, center.x + max_offset)
	if not is_buildable_cell(cell + Vector2i.UP):
		clamped.y = maxf(clamped.y, center.y - max_offset)
	if not is_buildable_cell(cell + Vector2i.DOWN):
		clamped.y = minf(clamped.y, center.y + max_offset)
	return clamped


func _cache_entry_doors() -> void:
	_entry_doors.clear()
	if entry_doors_container == null:
		return
	for child: Node in entry_doors_container.get_children():
		if child is Door:
			_entry_doors.append(child as Door)


func _recalculate_grid_dimensions() -> void:
	half_viewport_size = GridConfig.get_shared().get_half_viewport_size()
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

	var left_col: int = clampi(mini(min_x + 1, center_col - min_step), 1, center_col - 2)
	var right_col: int = clampi(maxi(max_x - 1, center_col + min_step), center_col + 2, grid_columns - 2)

	var entry_row: int = top_wall_rows
	entry_cells = [
		Vector2i(left_col, entry_row),
		Vector2i(center_col, entry_row),
		Vector2i(right_col, entry_row),
	]
	exit_cell = Vector2i(center_col, grid_rows - 1)

	var max_merge_row: int = maxi(top_wall_rows + clearance, grid_rows - (min_step * 2 + 2))
	merge_row = clampi(top_wall_rows + 2, top_wall_rows + clearance, max_merge_row)

	var left_zone_max: int = maxi(min_x, center_col - min_step)
	var right_zone_min: int = mini(max_x, center_col + min_step)
	var zone_pick: int = rng.randi_range(0, 2)
	if zone_pick == 0:
		merge_col = rng.randi_range(min_x, left_zone_max)
	elif zone_pick == 1:
		merge_col = center_col
	else:
		merge_col = rng.randi_range(right_zone_min, max_x)

	var trunk_path: Array[Vector2i] = _build_winding_trunk(
		rng,
		Vector2i(merge_col, merge_row),
		exit_cell,
		min_x,
		max_x,
		center_col,
		min_step
	)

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
	var last_lane_max_y: int = mini(target_exit.y - min_step, target_exit.y - 3)

	var lane_rows: Array[int] = []
	var prev_y: int = start_cell.y
	while prev_y + min_step <= last_lane_max_y:
		var max_step: int = min_step + 1
		if lane_rows.is_empty() and prev_y + max_step + min_step > last_lane_max_y:
			max_step = min_step
		var chosen_y: int = mini(last_lane_max_y, prev_y + rng.randi_range(min_step, max_step))
		lane_rows.append(chosen_y)
		prev_y = chosen_y

	if lane_rows.is_empty():
		lane_rows.append(mini(last_lane_max_y, start_cell.y + min_step))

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
	if background_layer != null:
		background_layer.position = grid_offset
		background_layer.scale = Vector2(plat_scale, plat_scale)
	if platform_ledge_layer != null:
		platform_ledge_layer.position = grid_offset
		platform_ledge_layer.scale = Vector2(plat_scale, plat_scale)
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

	# 2. Populate TopPlatformLayer using Terrain Set 1 (3x3 minimal autotile + edge physics).
	if top_platform_layer.tile_set != null and platform_terrain_set >= 0 and platform_terrain_set < top_platform_layer.tile_set.get_terrain_sets_count():
		var platform_cells: Array[Vector2i] = []
		for row: int in range(top_wall_rows, grid_rows - 1):
			for col: int in range(grid_columns):
				var cell: Vector2i = Vector2i(col, row)
				if is_buildable_cell(cell):
					platform_cells.append(cell)
		top_platform_layer.set_cells_terrain_connect(platform_cells, platform_terrain_set, platform_terrain_id, false)

		# Copy south-ledge tiles to Y-sorted PlatformLedgeLayer for proper vertical occlusion.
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


func _sync_entry_doors() -> void:
	if _entry_doors.is_empty():
		_cache_entry_doors()
	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor()
	var door_y: float = grid_offset.y + float(top_wall_rows * cell_size) - float(cell_size)
	for i: int in range(mini(_entry_doors.size(), entry_cells.size())):
		var door: Door = _entry_doors[i]
		door.position = Vector2(cell_to_world(entry_cells[i]).x, door_y)
		door.scale = Vector2(scale_factor, scale_factor)


func _sync_exit_door() -> void:
	if exit_door == null:
		return
	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor()
	exit_door.position = cell_to_world(exit_cell)
	exit_door.scale = Vector2(scale_factor, scale_factor)
