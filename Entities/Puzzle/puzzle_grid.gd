@tool
class_name PuzzleGrid
extends Node2D
## Dedicated puzzle grid scene backed by Godot's AStar2D graph and rendered via TileMapLayer.
## Procedurally builds a main path (bottom to top-center door) and dead-end branches,
## enabling O(1) connected-tile validation for the player and shortest-path queries for zombies.

## Optional per-run cell size override (0 = read directly from GridConfig.get_shared().cell_size).
var _cell_size_override: int = 0

## Active logical cell size in pixels (read directly from GridConfig unless overridden).
var cell_size: int:
	get:
		return _cell_size_override if _cell_size_override > 0 else GridConfig.get_shared().cell_size
	set(value):
		_cell_size_override = maxi(1, value) if value != GridConfig.get_shared().cell_size else 0
		if is_node_ready():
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
		if is_node_ready():
			regenerate()
## Click in the Inspector to roll a new preview seed in the editor.
@export var reroll_preview: bool = false:
	set(value):
		if value:
			path_seed = randi_range(1, 999999)
		reroll_preview = false
## Number of dead-end risk/reward branches sprouting off the main path.
@export_range(0, 6, 1) var branch_count: int = 4:
	set(value):
		branch_count = value
		if is_node_ready():
			regenerate()
## Minimum length (in cells) of each dead-end branch.
@export_range(1, 10, 1) var min_branch_length: int = 3:
	set(value):
		min_branch_length = mini(value, max_branch_length)
		if is_node_ready():
			regenerate()
## Maximum length (in cells) of each dead-end branch.
@export_range(1, 12, 1) var max_branch_length: int = 5:
	set(value):
		max_branch_length = maxi(value, min_branch_length)
		if is_node_ready():
			regenerate()
## Minimum empty cells between parallel switchback corridors and outer flanks.
@export_range(1, 3, 1) var min_clearance_cells: int = 1:
	set(value):
		min_clearance_cells = clampi(value, 1, 3)
		if is_node_ready():
			regenerate()

@export_group("Visuals")
## Fill non-path playable cells with store obstacles from Art/Obstacles.
@export var fill_obstacles: bool = true:
	set(value):
		fill_obstacles = value
		if is_node_ready():
			regenerate()

@export_group("TileMap Terrains")
## Terrain set index in the TileSet used by FloorLayer (3x3 minimal autotile).
@export var floor_terrain_set: int = 0:
	set(value):
		floor_terrain_set = value
		if is_node_ready():
			_rebuild_tilemaps()
## Terrain index inside floor_terrain_set used by FloorLayer.
@export var floor_terrain_id: int = 0:
	set(value):
		floor_terrain_id = value
		if is_node_ready():
			_rebuild_tilemaps()
## Source ID in the TileSet containing the PuzzlePathAutotile sheet (matched via AStar2D connections).
@export var path_source_id: int = 1:
	set(value):
		path_source_id = value
		if is_node_ready():
			_rebuild_tilemaps()

@onready var floor_layer: TileMapLayer = $FloorLayer
@onready var path_layer: TileMapLayer = $PathLayer
@onready var dim_path_layer: TileMapLayer = get_node_or_null(^"DimPathLayer") as TileMapLayer
@onready var obstacle_drawer: Node2D = get_node_or_null(^"ObstacleDrawer") as Node2D
@onready var exit_door: DefenseDoor = get_node_or_null(^"ExitDoor") as DefenseDoor

## Total grid width in cells (border + playable_columns + border).
var grid_columns: int = 13
## Total grid height in cells (border + top_wall_rows + playable_rows + border).
var grid_rows: int = 15
## Top-left pixel origin placing the puzzle room centered within the half-viewport.
var grid_offset: Vector2 = Vector2.ZERO
## Half-viewport dimensions from GridConfig / ProjectSettings (312x360 with 16px logical separator).
var half_viewport_size: Vector2i = Vector2i(312, 360)

## AStar2D navigation graph containing only valid path cells and their explicit corridor connections.
var astar: AStar2D = AStar2D.new()
## Ordered cells of the main path from bottom start to top-center door.
var main_path: Array[Vector2i] = []
## Dead-end branches: each entry is
## { "junction_index": int, "junction_cell": Vector2i, "parent_branch": int, "parent_cell_index": int, "cells": Array[Vector2i] }.
var branches: Array[Dictionary] = []
## Placed store obstacles filling empty playable tiles:
## each entry is { "cell": Vector2i, "footprint": Vector2i, "texture": Texture2D, "region": Rect2 }.
var placed_obstacles: Array[Dictionary] = []

var _has_upgrade_visual_state: bool = false
## Map of branch_index -> UpgradeItemData for branch tips that still hold an uncollected upgrade.
var _available_branch_items: Dictionary = {}
var _overlay_drawer: Node2D = null

## Default accent color for branch upgrade indicators (also referenced by PuzzleLevel).
const COLOR_BRANCH_TIP: Color = Color(0.92, 0.68, 0.22, 1.0)
const MAX_GENERATION_ATTEMPTS: int = 24

const TEX_OBSTACLE_SHELF_PAINT: Texture2D = preload("res://Art/Obstacles/obstacle_shelf_paint.png")
const TEX_OBSTACLE_PALLET_DRYWALL: Texture2D = preload("res://Art/Obstacles/obstacle_pallet_drywall.png")
const TEX_OBSTACLE_PALLET_SALT: Texture2D = preload("res://Art/Obstacles/obstacle_pallet_salt.png")
const TEX_OBSTACLE_FRIDGE: Texture2D = preload("res://Art/Obstacles/obstacle_appliance_fridge.png")
const TEX_OBSTACLE_WASHER: Texture2D = preload("res://Art/Obstacles/obstacle_appliance_washer.png")
const TEX_OBSTACLE_RACKS: Texture2D = preload("res://Art/Obstacles/obstacle_racks.png")
const TEX_OBSTACLE_BARREL: Texture2D = preload("res://Art/Obstacles/obstacle_barrel.png")
const TEX_OBSTACLE_BARREL_YELLOW: Texture2D = preload("res://Art/Obstacles/obstacle_barrel_yellow.png")
const TEX_OBSTACLE_TOOLBOX: Texture2D = preload("res://Art/Obstacles/obstacle_toolbox.png")
const TEX_OBSTACLE_BOX: Texture2D = preload("res://Art/Obstacles/obstacle_box.png")
const TEX_FALLBACK_UPGRADE: Texture2D = preload("res://Art/placeholder-upgrade-box-24x24.svg")

## Maps a 4-bit cardinal AStar connection mask (N=1, E=2, S=4, W=8) to its exact
## atlas coordinate in the 12x4 PuzzlePathAutotile sheet so non-connected adjacent cells keep walls.
const PATH_CARDINAL_MASK_TO_ATLAS: Array[Vector2i] = [
	Vector2i(0, 3), # 0:  isolated
	Vector2i(0, 2), # 1:  N
	Vector2i(1, 3), # 2:  E
	Vector2i(4, 2), # 3:  N | E
	Vector2i(0, 0), # 4:  S
	Vector2i(0, 1), # 5:  N | S
	Vector2i(4, 0), # 6:  E | S
	Vector2i(4, 1), # 7:  N | E | S
	Vector2i(3, 3), # 8:  W
	Vector2i(6, 2), # 9:  N | W
	Vector2i(2, 3), # 10: E | W
	Vector2i(5, 2), # 11: N | E | W
	Vector2i(6, 0), # 12: S | W
	Vector2i(6, 1), # 13: N | S | W
	Vector2i(5, 0), # 14: E | S | W
	Vector2i(5, 1), # 15: N | E | S | W
]

const CARDINAL_DIRECTIONS: Array[Vector2i] = [
	Vector2i.UP,
	Vector2i.RIGHT,
	Vector2i.DOWN,
	Vector2i.LEFT,
]


class _OverlayDrawer extends Node2D:
	var grid: PuzzleGrid
	var elapsed_time: float = 0.0

	func _process(delta: float) -> void:
		if grid == null or not grid.has_animated_branch_upgrade():
			set_process(false)
			return
		elapsed_time += delta
		queue_redraw()

	func _draw() -> void:
		if grid != null:
			grid.draw_overlays_on_canvas(self, elapsed_time)


func _ready() -> void:
	_bind_obstacle_drawer()
	_ensure_overlay_drawer()
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(regenerate):
		cfg.changed.connect(regenerate)
	regenerate()


## Applies cell size and branch count together and regenerates the grid once.
func configure_difficulty(
	new_cell_size: int,
	new_branch_count: int = -1
) -> void:
	_cell_size_override = maxi(1, new_cell_size) if new_cell_size != GridConfig.get_shared().cell_size else 0
	if new_branch_count >= 0:
		branch_count = new_branch_count
	regenerate()


## Returns the number of steps required to push the box from start to the door along the main path.
func get_main_path_step_count() -> int:
	return maxi(0, main_path.size() - 2)


## Generates a fresh main path, dead-end branches, store obstacles, and rebuilds AStar2D and TileMaps.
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

	var best_main_path: Array[Vector2i] = []
	var best_branches: Array[Dictionary] = []
	var best_occupied: Dictionary = {}

	for _attempt: int in range(MAX_GENERATION_ATTEMPTS):
		var occupied: Dictionary = {}
		var cand_main: Array[Vector2i] = _generate_main_path(rng, occupied)
		main_path = cand_main
		var cand_branches: Array[Dictionary] = _generate_branches(rng, occupied)

		if best_main_path.is_empty() or cand_branches.size() > best_branches.size():
			best_main_path = cand_main
			best_branches = cand_branches
			best_occupied = occupied
		if cand_branches.size() >= branch_count:
			break

	main_path = best_main_path
	branches = best_branches
	placed_obstacles = _generate_obstacles(rng, best_occupied) if fill_obstacles else []

	_rebuild_astar_graph()
	_rebuild_tilemaps()
	_sync_exit_door()
	_redraw_obstacles()
	_redraw_overlays()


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


## Updates which branch tips still hold uncollected upgrades (branch_index -> UpgradeItemData).
func set_upgrade_visual_state(available_branch_items: Dictionary) -> void:
	_has_upgrade_visual_state = true
	_available_branch_items = available_branch_items.duplicate()
	_rebuild_path_layers()
	_redraw_overlays()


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


## Opens the top-center ExitDoor when a zombie spawns or an upgrade box is delivered.
func open_exit_door() -> void:
	if exit_door != null:
		exit_door.open()


func _sync_exit_door() -> void:
	if exit_door == null:
		return
	var door_pos: Vector2 = cell_to_world(get_door_cell())
	exit_door.position = Vector2(door_pos.x, door_pos.y - float(cell_size) * 0.5)
	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor(cell_size)
	exit_door.scale = Vector2(scale_factor, scale_factor)


## Returns the index of cell in main_path, or -1 if it is not on the main path.
func get_main_path_index(cell: Vector2i) -> int:
	return main_path.find(cell)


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


## Draws placed store obstacles filling non-path playable cells.
func draw_obstacles_on_canvas(canvas: CanvasItem) -> void:
	if cell_size <= 0 or placed_obstacles.is_empty():
		return
	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor(cell_size)
	for obs: Dictionary in placed_obstacles:
		var tex: Texture2D = obs["texture"] as Texture2D
		if tex == null:
			continue
		var cell: Vector2i = obs["cell"]
		var footprint: Vector2i = obs["footprint"]
		var region: Rect2 = obs["region"]
		var flip_h: bool = bool(obs.get("flip_h", false))
		var slot_pos: Vector2 = grid_offset + Vector2(float(cell.x * cell_size), float(cell.y * cell_size))
		var slot_size: Vector2 = Vector2(float(footprint.x * cell_size), float(footprint.y * cell_size))
		var draw_size: Vector2 = region.size * scale_factor
		var draw_pos: Vector2 = Vector2(
			slot_pos.x + (slot_size.x - draw_size.x) * 0.5,
			slot_pos.y + slot_size.y - draw_size.y
		)
		if flip_h:
			canvas.draw_set_transform(Vector2(draw_pos.x + draw_size.x, draw_pos.y), 0.0, Vector2(-1.0, 1.0))
			canvas.draw_texture_rect_region(tex, Rect2(Vector2.ZERO, draw_size), region)
			canvas.draw_set_transform(Vector2.ZERO)
		else:
			canvas.draw_texture_rect_region(tex, Rect2(draw_pos, draw_size), region)


## Returns true if any currently visible branch upgrade uses an animated ground sprite sheet.
func has_animated_branch_upgrade() -> bool:
	for b_idx: int in range(branches.size()):
		if not _is_branch_lit(b_idx):
			continue
		var tip_item: UpgradeItemData = _available_branch_items.get(b_idx, null) as UpgradeItemData
		if tip_item != null and tip_item.ground_visuals != null and tip_item.ground_visuals.is_animated():
			return true
	return false


## Draws dynamic upgrade ground sprites on top of the TileMaps.
func draw_overlays_on_canvas(canvas: CanvasItem, elapsed_time: float = 0.0) -> void:
	if cell_size <= 0:
		return

	# Branch upgrade ground sprites on uncollected dead-end tips.
	for b_idx: int in range(branches.size()):
		var branch: Dictionary = branches[b_idx]
		var branch_cells: Array[Vector2i] = branch["cells"]
		if branch_cells.is_empty():
			continue
		if _is_branch_lit(b_idx):
			var tip_item: UpgradeItemData = _available_branch_items.get(b_idx, null) as UpgradeItemData
			_draw_branch_upgrade_sprite(canvas, branch_cells[branch_cells.size() - 1], tip_item, elapsed_time)


func _bind_obstacle_drawer() -> void:
	if obstacle_drawer == null:
		return
	if not obstacle_drawer.draw.is_connected(_on_obstacle_drawer_draw):
		obstacle_drawer.draw.connect(_on_obstacle_drawer_draw)


func _on_obstacle_drawer_draw() -> void:
	if obstacle_drawer != null:
		draw_obstacles_on_canvas(obstacle_drawer)


func _redraw_obstacles() -> void:
	if obstacle_drawer != null and is_instance_valid(obstacle_drawer):
		obstacle_drawer.queue_redraw()


func _ensure_overlay_drawer() -> void:
	if _overlay_drawer != null and is_instance_valid(_overlay_drawer):
		return
	var drawer: _OverlayDrawer = _OverlayDrawer.new()
	drawer.name = "OverlayDrawer"
	drawer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	drawer.grid = self
	drawer.set_process(false)
	add_child(drawer)
	_overlay_drawer = drawer


func _redraw_overlays() -> void:
	if _overlay_drawer != null and is_instance_valid(_overlay_drawer):
		var drawer: _OverlayDrawer = _overlay_drawer as _OverlayDrawer
		if drawer != null:
			drawer.elapsed_time = 0.0
			drawer.set_process(has_animated_branch_upgrade())
		_overlay_drawer.queue_redraw()


func _is_branch_lit(branch_index: int) -> bool:
	if branch_index < 0 or branch_index >= branches.size():
		return false
	if not _has_upgrade_visual_state:
		return branch_index == 0
	return _available_branch_items.get(branch_index, null) != null


func _get_lit_path_cells() -> Dictionary:
	var lit: Dictionary = {}
	for cell: Vector2i in main_path:
		lit[cell] = true
	for b_idx: int in range(branches.size()):
		if not _is_branch_lit(b_idx):
			continue
		var branch_cells: Array[Vector2i] = branches[b_idx]["cells"]
		for cell: Vector2i in branch_cells:
			lit[cell] = true
		# If this lit branch is a sub-branch, also light the corridor leading to it along parent branches.
		var parent_idx: int = int(branches[b_idx].get("parent_branch", -1))
		var parent_cell_idx: int = int(branches[b_idx].get("parent_cell_index", -1))
		while parent_idx >= 0 and parent_idx < branches.size():
			var p_cells: Array[Vector2i] = branches[parent_idx]["cells"]
			var limit: int = mini(parent_cell_idx, p_cells.size() - 1)
			for ci: int in range(limit + 1):
				lit[p_cells[ci]] = true
			parent_cell_idx = int(branches[parent_idx].get("parent_cell_index", -1))
			parent_idx = int(branches[parent_idx].get("parent_branch", -1))
	return lit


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


func _sync_tilemap_transforms() -> void:
	var layers: Array[TileMapLayer] = [floor_layer, path_layer, dim_path_layer]
	for layer: TileMapLayer in layers:
		if layer == null:
			continue
		var tile_px: float = float(layer.tile_set.tile_size.x) if layer.tile_set != null and layer.tile_set.tile_size.x > 0 else float(cell_size)
		var layer_scale: float = float(cell_size) / maxf(1.0, tile_px)
		layer.position = grid_offset
		layer.scale = Vector2(layer_scale, layer_scale)


func _rebuild_tilemaps() -> void:
	if floor_layer == null or path_layer == null:
		return

	_sync_tilemap_transforms()
	floor_layer.clear()

	# 1. Populate FloorLayer across the playable interior using Terrain Set 0 (3x3 minimal autotile).
	if floor_layer.tile_set != null and floor_terrain_set >= 0 and floor_terrain_set < floor_layer.tile_set.get_terrain_sets_count():
		var playable: Rect2i = get_playable_rect()
		var floor_cells: Array[Vector2i] = []
		for row: int in range(playable.position.y, playable.end.y):
			for col: int in range(playable.position.x, playable.end.x):
				floor_cells.append(Vector2i(col, row))
		floor_layer.set_cells_terrain_connect(floor_cells, floor_terrain_set, floor_terrain_id, false)

	# 2. Populate PathLayer (lit) and DimPathLayer (lights-out) from explicit AStar2D connections.
	_rebuild_path_layers()


func _resolve_path_source_id(tile_set: TileSet) -> int:
	if tile_set == null:
		return -1
	if tile_set.has_source(path_source_id) and tile_set.get_source(path_source_id) is TileSetAtlasSource:
		return path_source_id
	for i: int in range(tile_set.get_source_count()):
		var sid: int = tile_set.get_source_id(i)
		if tile_set.get_source(sid) is TileSetAtlasSource:
			return sid
	return -1


## Builds a 16-entry lookup table mapping 4-bit cardinal connection masks (N=1, E=2, S=4, W=8)
## to atlas coordinates by reading the TileSetAtlasSource's terrain peering bits (preferring 0 corner bits
## so 1-tile-wide corridors keep crisp inner corners on any 3x3 minimal autotile sheet).
func _build_cardinal_atlas_lookup(tile_set: TileSet, source_id: int) -> Array[Vector2i]:
	var lookup: Array[Vector2i] = PATH_CARDINAL_MASK_TO_ATLAS.duplicate()
	if tile_set == null or not tile_set.has_source(source_id):
		return lookup
	var atlas: TileSetAtlasSource = tile_set.get_source(source_id) as TileSetAtlasSource
	if atlas == null:
		return lookup

	var best_corners: Array[int] = []
	best_corners.resize(16)
	for i: int in range(16):
		best_corners[i] = 999

	var found_any_terrain: bool = false
	for idx: int in range(atlas.get_tiles_count()):
		var coord: Vector2i = atlas.get_tile_id(idx)
		var data: TileData = atlas.get_tile_data(coord, 0)
		if data == null or data.terrain_set < 0 or data.terrain < 0:
			continue
		found_any_terrain = true
		var t: int = data.terrain
		var mask: int = 0
		if data.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_TOP_SIDE) == t:
			mask |= 1
		if data.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_RIGHT_SIDE) == t:
			mask |= 2
		if data.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_BOTTOM_SIDE) == t:
			mask |= 4
		if data.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_LEFT_SIDE) == t:
			mask |= 8

		var corners: int = 0
		if data.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_TOP_LEFT_CORNER) == t:
			corners += 1
		if data.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_TOP_RIGHT_CORNER) == t:
			corners += 1
		if data.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_BOTTOM_LEFT_CORNER) == t:
			corners += 1
		if data.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_BOTTOM_RIGHT_CORNER) == t:
			corners += 1

		if corners < best_corners[mask]:
			best_corners[mask] = corners
			lookup[mask] = coord

	return lookup if found_any_terrain else PATH_CARDINAL_MASK_TO_ATLAS.duplicate()


func _rebuild_path_layers() -> void:
	if path_layer == null:
		return
	path_layer.clear()
	if dim_path_layer != null:
		dim_path_layer.clear()

	var lit_source_id: int = _resolve_path_source_id(path_layer.tile_set)
	if lit_source_id == -1:
		return
	var lit_lookup: Array[Vector2i] = _build_cardinal_atlas_lookup(path_layer.tile_set, lit_source_id)

	var dim_source_id: int = -1
	var dim_lookup: Array[Vector2i] = lit_lookup
	if dim_path_layer != null and dim_path_layer.tile_set != null:
		dim_source_id = _resolve_path_source_id(dim_path_layer.tile_set)
		if dim_path_layer.tile_set == path_layer.tile_set and dim_source_id == lit_source_id:
			dim_lookup = lit_lookup
		elif dim_source_id != -1:
			dim_lookup = _build_cardinal_atlas_lookup(dim_path_layer.tile_set, dim_source_id)

	var lit_cells: Dictionary = _get_lit_path_cells()
	var door_cell: Vector2i = get_door_cell()
	var seen: Dictionary = {}
	var all_path_cells: Array[Vector2i] = []
	for cell: Vector2i in main_path:
		if not seen.has(cell):
			seen[cell] = true
			all_path_cells.append(cell)
	for branch: Dictionary in branches:
		var branch_cells: Array[Vector2i] = branch["cells"]
		for cell: Vector2i in branch_cells:
			if not seen.has(cell):
				seen[cell] = true
				all_path_cells.append(cell)

	for cell: Vector2i in all_path_cells:
		var mask: int = 0
		if cell == door_cell or are_cells_connected(cell, cell + Vector2i.UP):
			mask |= 1
		if are_cells_connected(cell, cell + Vector2i.RIGHT):
			mask |= 2
		if are_cells_connected(cell, cell + Vector2i.DOWN):
			mask |= 4
		if are_cells_connected(cell, cell + Vector2i.LEFT):
			mask |= 8
		if lit_cells.has(cell) or dim_path_layer == null or dim_source_id == -1:
			path_layer.set_cell(cell, lit_source_id, lit_lookup[mask])
		else:
			dim_path_layer.set_cell(cell, dim_source_id, dim_lookup[mask])


func _draw_branch_upgrade_sprite(
	canvas: CanvasItem,
	cell: Vector2i,
	item: UpgradeItemData,
	elapsed_time: float
) -> void:
	var center: Vector2 = cell_to_world(cell)
	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor(cell_size)

	if item == null or item.ground_visuals == null or not item.ground_visuals.draw_on_canvas(canvas, center, scale_factor, elapsed_time):
		var fallback_accent: Color = item.accent_color if item != null else COLOR_BRANCH_TIP
		var draw_size: Vector2 = TEX_FALLBACK_UPGRADE.get_size() * scale_factor
		canvas.draw_texture_rect(TEX_FALLBACK_UPGRADE, Rect2(center - draw_size * 0.5, draw_size), false, fallback_accent)

	# Draw short tag pill above the ground sprite for clear readability.
	var accent: Color = item.accent_color if item != null else COLOR_BRANCH_TIP
	var tag: String = item.short_tag if item != null else "?"
	var pill_w: float = maxf(22.0, float(cell_size) * 0.96)
	var pill_h: float = maxf(10.0, float(cell_size) * 0.44)
	var pill_pos: Vector2 = Vector2(center.x - pill_w * 0.5, center.y - float(cell_size) * 0.5 - pill_h - 1.0)
	var pill_rect: Rect2 = Rect2(pill_pos, Vector2(pill_w, pill_h))
	canvas.draw_rect(pill_rect, Color(0.06, 0.08, 0.12, 0.92), true)
	canvas.draw_rect(pill_rect, accent, false, 1.2)
	var font: Font = ThemeDB.fallback_font
	if font != null:
		var font_size: int = maxi(7, int(round(float(cell_size) * 0.32)))
		canvas.draw_string(
			font,
			Vector2(pill_rect.position.x, pill_rect.position.y + pill_h * 0.5 + float(font_size) * 0.36),
			tag,
			HORIZONTAL_ALIGNMENT_CENTER,
			pill_w,
			font_size,
			accent
		)


func _generate_main_path(rng: RandomNumberGenerator, occupied: Dictionary) -> Array[Vector2i]:
	var playable: Rect2i = get_playable_rect()
	var center_col: int = playable.position.x + floori(float(playable.size.x) * 0.5)
	var top_row: int = playable.position.y
	var bottom_row: int = playable.end.y - 1
	var door_cell: Vector2i = Vector2i(center_col, top_row - 1)
	var pre_door_cell: Vector2i = Vector2i(center_col, top_row)

	# Pick any starting column along the bottom excluding the far-left and far-right corners.
	var min_start_col: int = playable.position.x + 1
	var max_start_col: int = playable.end.x - 2
	var start_col: int = center_col
	if min_start_col <= max_start_col:
		start_col = rng.randi_range(min_start_col, max_start_col)

	var start_cell: Vector2i = Vector2i(start_col, bottom_row)
	var box_start_cell: Vector2i = start_cell + Vector2i.UP

	var clearance: int = clampi(min_clearance_cells, 1, 3)
	var min_step: int = clearance + 1
	var min_x: int = playable.position.x + clearance
	var max_x: int = playable.end.x - 1 - clearance
	if min_x > max_x:
		min_x = playable.position.x
		max_x = playable.end.x - 1

	# Choose switchback horizontal lane rows going upward from box_start_cell toward top_row,
	# spaced by at least min_step so parallel aisles keep >= clearance empty rows between them.
	var lane_rows: Array[int] = []
	var first_lane_y: int = maxi(top_row, box_start_cell.y - rng.randi_range(1, 2))
	lane_rows.append(first_lane_y)
	var prev_y: int = first_lane_y
	while prev_y - min_step >= top_row:
		var max_step: int = min_step + 1
		if lane_rows.size() == 1 and prev_y - max_step - min_step < top_row:
			max_step = min_step
		var chosen_y: int = maxi(top_row, prev_y - rng.randi_range(min_step, max_step))
		lane_rows.append(chosen_y)
		prev_y = chosen_y

	# Decide initial horizontal sweep direction based on start_col so the first turn spans wide.
	var go_right: bool
	if start_col < center_col:
		go_right = true
	elif start_col > center_col:
		go_right = false
	else:
		go_right = rng.randi_range(0, 1) == 0

	var left_turn_max: int = maxi(min_x, center_col - min_step)
	var right_turn_min: int = mini(max_x, center_col + min_step)

	var path: Array[Vector2i] = [start_cell, box_start_cell]
	var current: Vector2i = box_start_cell

	for i: int in range(lane_rows.size()):
		var lane_y: int = lane_rows[i]
		# Step vertically up to this switchback lane.
		var vertical_end: Vector2i = Vector2i(current.x, lane_y)
		_append_straight_segment(path, current, vertical_end)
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
		_append_straight_segment(path, current, horizontal_end)
		current = horizontal_end

	# Final vertical ascent straight into pre_door_cell and the top-center door.
	_append_straight_segment(path, current, pre_door_cell)
	_append_straight_segment(path, pre_door_cell, door_cell)

	for cell: Vector2i in path:
		occupied[cell] = true
	return path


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


func _generate_branches(rng: RandomNumberGenerator, occupied: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if branch_count <= 0 or main_path.size() < 6:
		return result

	var used_junctions: Array[int] = []

	# Pass 1: Well-spaced branches off the main path at full target length.
	_try_add_main_path_branches(rng, occupied, result, used_junctions, 3, min_branch_length, max_branch_length)
	# Pass 2: Closer spacing and shorter branches off the main path.
	if result.size() < branch_count:
		_try_add_main_path_branches(rng, occupied, result, used_junctions, 2, mini(2, min_branch_length), max_branch_length)
	# Pass 3: Sub-branches sprouting off existing branches' interior cells (never off a branch tip).
	if result.size() < branch_count:
		_try_add_sub_branches(rng, occupied, result, mini(2, min_branch_length), max_branch_length)
	# Pass 4: Final fallback allowing spacing 1 and length >= 1 on main path or sub-branches.
	if result.size() < branch_count:
		_try_add_main_path_branches(rng, occupied, result, used_junctions, 1, 1, max_branch_length)
	if result.size() < branch_count:
		_try_add_sub_branches(rng, occupied, result, 1, max_branch_length)

	return result


func _try_add_main_path_branches(
	rng: RandomNumberGenerator,
	occupied: Dictionary,
	result: Array[Dictionary],
	used_junctions: Array[int],
	min_spacing: int,
	min_len: int,
	max_len: int
) -> void:
	var candidate_indices: Array[int] = []
	for i: int in range(2, main_path.size() - 2):
		if used_junctions.has(i):
			continue
		candidate_indices.append(i)

	_shuffle_int_array(candidate_indices, rng)

	for idx: int in candidate_indices:
		if result.size() >= branch_count:
			break

		var too_close: bool = false
		for used_idx: int in used_junctions:
			if absi(used_idx - idx) < min_spacing:
				too_close = true
				break
		if too_close:
			continue

		var junction_cell: Vector2i = main_path[idx]
		var target_len: int = rng.randi_range(min_len, maxi(min_len, max_len))
		var branch_cells: Array[Vector2i] = _try_grow_branch(junction_cell, target_len, rng, occupied)
		if branch_cells.size() >= min_len:
			for c: Vector2i in branch_cells:
				occupied[c] = true
			used_junctions.append(idx)
			result.append({
				"junction_index": idx,
				"junction_cell": junction_cell,
				"parent_branch": -1,
				"parent_cell_index": -1,
				"cells": branch_cells,
			})


func _try_add_sub_branches(
	rng: RandomNumberGenerator,
	occupied: Dictionary,
	result: Array[Dictionary],
	min_len: int,
	max_len: int
) -> void:
	var candidates: Array[Dictionary] = []
	for b_idx: int in range(result.size()):
		var b_cells: Array[Vector2i] = result[b_idx]["cells"]
		# Exclude the last cell (tip) so the parent branch keeps its own distinct dead-end tip.
		for c_idx: int in range(b_cells.size() - 1):
			candidates.append({
				"parent_branch": b_idx,
				"parent_cell_index": c_idx,
				"junction_index": int(result[b_idx]["junction_index"]),
				"junction_cell": b_cells[c_idx],
			})

	for i: int in range(candidates.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Dictionary = candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = tmp

	for cand: Dictionary in candidates:
		if result.size() >= branch_count:
			break
		var junction_cell: Vector2i = cand["junction_cell"]
		var target_len: int = rng.randi_range(min_len, maxi(min_len, max_len))
		var branch_cells: Array[Vector2i] = _try_grow_branch(junction_cell, target_len, rng, occupied)
		if branch_cells.size() >= min_len:
			for c: Vector2i in branch_cells:
				occupied[c] = true
			result.append({
				"junction_index": int(cand["junction_index"]),
				"junction_cell": junction_cell,
				"parent_branch": int(cand["parent_branch"]),
				"parent_cell_index": int(cand["parent_cell_index"]),
				"cells": branch_cells,
			})


func _shuffle_int_array(arr: Array[int], rng: RandomNumberGenerator) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: int = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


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


func _get_obstacle_tiers() -> Array[Array]:
	var racks_l_right: Array[Vector2i] = [
		Vector2i(2, 0), Vector2i(3, 0),
		Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1),
		Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2),
	]
	var racks_l_left: Array[Vector2i] = [
		Vector2i(0, 0), Vector2i(1, 0),
		Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1),
		Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2),
	]
	return [
		# Area 10 (4x3 L-shaped racks, normal and horizontally flipped)
		[
			{ "footprint": Vector2i(4, 3), "cells": racks_l_right, "flip_h": false, "texture": TEX_OBSTACLE_RACKS, "region": Rect2(0, 0, 96, 72) },
			{ "footprint": Vector2i(4, 3), "cells": racks_l_left, "flip_h": true, "texture": TEX_OBSTACLE_RACKS, "region": Rect2(0, 0, 96, 72) },
		],
		# Area 9 (3x3)
		[
			{ "footprint": Vector2i(3, 3), "texture": TEX_OBSTACLE_SHELF_PAINT, "region": Rect2(0, 0, 72, 72) },
		],
		# Area 6 (3x2, 2x3)
		[
			{ "footprint": Vector2i(3, 2), "texture": TEX_OBSTACLE_PALLET_DRYWALL, "region": Rect2(0, 0, 72, 48) },
			{ "footprint": Vector2i(3, 2), "texture": TEX_OBSTACLE_PALLET_SALT, "region": Rect2(0, 0, 72, 48) },
			{ "footprint": Vector2i(2, 3), "texture": TEX_OBSTACLE_FRIDGE, "region": Rect2(0, 0, 48, 72) },
		],
		# Area 4 (2x2)
		[
			{ "footprint": Vector2i(2, 2), "texture": TEX_OBSTACLE_WASHER, "region": Rect2(0, 0, 48, 48) },
		],
		# Area 2 (1x2, 2x1)
		[
			{ "footprint": Vector2i(1, 2), "texture": TEX_OBSTACLE_BARREL, "region": Rect2(0, 0, 24, 48) },
			{ "footprint": Vector2i(1, 2), "texture": TEX_OBSTACLE_BARREL_YELLOW, "region": Rect2(0, 0, 24, 48) },
			{ "footprint": Vector2i(2, 1), "texture": TEX_OBSTACLE_TOOLBOX, "region": Rect2(0, 0, 48, 24) },
		],
		# Area 1 (1x1 cardboard boxes)
		[
			{ "footprint": Vector2i(1, 1), "texture": TEX_OBSTACLE_BOX, "region": Rect2(0, 0, 24, 24) },
			{ "footprint": Vector2i(1, 1), "texture": TEX_OBSTACLE_BOX, "region": Rect2(24, 0, 24, 24) },
			{ "footprint": Vector2i(1, 1), "texture": TEX_OBSTACLE_BOX, "region": Rect2(48, 0, 24, 24) },
			{ "footprint": Vector2i(1, 1), "texture": TEX_OBSTACLE_BOX, "region": Rect2(72, 0, 24, 24) },
		],
	]


func _generate_obstacles(rng: RandomNumberGenerator, occupied: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var playable: Rect2i = get_playable_rect()

	var empty_cells: Dictionary = {}
	var all_playable_cells: Array[Vector2i] = []
	for row: int in range(playable.position.y, playable.end.y):
		for col: int in range(playable.position.x, playable.end.x):
			var cell: Vector2i = Vector2i(col, row)
			all_playable_cells.append(cell)
			if not occupied.has(cell):
				empty_cells[cell] = true

	var tiers: Array[Array] = _get_obstacle_tiers()
	for tier: Array in tiers:
		if empty_cells.is_empty():
			break
		# Shuffle scan order per tier so multi-tile store fixtures distribute organically.
		var scan_cells: Array[Vector2i] = all_playable_cells.duplicate()
		for i: int in range(scan_cells.size() - 1, 0, -1):
			var j: int = rng.randi_range(0, i)
			var tmp: Vector2i = scan_cells[i]
			scan_cells[i] = scan_cells[j]
			scan_cells[j] = tmp

		for origin: Vector2i in scan_cells:
			# Shuffle obstacle definitions within this area tier.
			var order: Array[int] = []
			for k: int in range(tier.size()):
				order.append(k)
			_shuffle_int_array(order, rng)

			for idx: int in order:
				var def: Dictionary = tier[idx]
				var fp: Vector2i = def["footprint"]
				var rel_cells: Array[Vector2i] = _get_obstacle_relative_cells(def)
				if _can_place_obstacle(origin, rel_cells, empty_cells):
					_mark_obstacle_cells(origin, rel_cells, empty_cells)
					result.append({
						"cell": origin,
						"footprint": fp,
						"cells": rel_cells,
						"flip_h": bool(def.get("flip_h", false)),
						"texture": def["texture"],
						"region": def["region"],
					})
					break

	return result


func _get_obstacle_relative_cells(def: Dictionary) -> Array[Vector2i]:
	if def.has("cells"):
		return def["cells"] as Array[Vector2i]
	var fp: Vector2i = def["footprint"]
	var cells: Array[Vector2i] = []
	for dy: int in range(fp.y):
		for dx: int in range(fp.x):
			cells.append(Vector2i(dx, dy))
	return cells


func _can_place_obstacle(origin: Vector2i, rel_cells: Array[Vector2i], empty_cells: Dictionary) -> bool:
	for offset: Vector2i in rel_cells:
		if not empty_cells.has(origin + offset):
			return false
	return true


func _mark_obstacle_cells(origin: Vector2i, rel_cells: Array[Vector2i], empty_cells: Dictionary) -> void:
	for offset: Vector2i in rel_cells:
		empty_cells.erase(origin + offset)


func _is_interior_cell(cell: Vector2i) -> bool:
	var playable: Rect2i = get_playable_rect()
	return playable.has_point(cell)


func _count_occupied_neighbors(cell: Vector2i, occupied: Dictionary) -> int:
	var count: int = 0
	for d: Vector2i in CARDINAL_DIRECTIONS:
		if occupied.has(cell + d):
			count += 1
	return count
