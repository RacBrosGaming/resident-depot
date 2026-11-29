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
## Shared pickup scene spawned on lit dead-end branch tips.
@export var upgrade_pickup_scene: PackedScene = preload("res://Entities/upgrade_pickup.tscn")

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
## Ordered walkable cells of the main path (2-wide corridors + top-center door cell).
var main_path: Array[Vector2i] = []
## Dead-end 2-wide branches: each entry is
## { "junction_macro": Vector2i, "parent_branch": int, "parent_cell_index": int, "tip_macro": Vector2i, "tip_cells": Array[Vector2i], "cells": Array[Vector2i] }.
var branches: Array[Dictionary] = []
## Placed store obstacles filling empty playable tiles:
## each entry is { "cell": Vector2i, "footprint": Vector2i, "texture": Texture2D, "region": Rect2 }.
var placed_obstacles: Array[Dictionary] = []
## Junk barricades blocking the 2-cell entrances of inactive branches (drawn at full brightness).
var placed_barricades: Array[Dictionary] = []

var _main_macro_path: Array[Vector2i] = []
var _start_macro_cell: Vector2i = Vector2i.ZERO
var _wall_colliders_body: StaticBody2D = null
var _barricade_drawer: Node2D = null
var _has_upgrade_visual_state: bool = false
## Map of branch_index -> UpgradeItemData for branch tips that still hold an uncollected upgrade.
var _available_branch_items: Dictionary = {}
## Set of branch_index -> true for branches that are active (open) on the current puzzle run.
var _active_branch_set: Dictionary = {}
var _branch_pickups_container: Node2D = null
var _branch_pickups: Dictionary = {}
var _barricade_seed: int = 1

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


func _ready() -> void:
	_bind_obstacle_drawer()
	_ensure_barricade_drawer()
	_ensure_branch_pickups_container()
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


## Returns the number of steps required to move from start to the door along the main path.
func get_main_path_step_count() -> int:
	return maxi(0, main_path.size() - 1)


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
	var best_main_macro: Array[Vector2i] = []
	var best_start_macro: Vector2i = Vector2i.ZERO
	var best_branches: Array[Dictionary] = []
	var best_occupied: Dictionary = {}

	for _attempt: int in range(MAX_GENERATION_ATTEMPTS):
		var occupied: Dictionary = {}
		var used_macro: Dictionary = {}
		var cand_main: Array[Vector2i] = _generate_main_path(rng, occupied, used_macro)
		main_path = cand_main
		var cand_branches: Array[Dictionary] = _generate_branches(rng, occupied, used_macro)

		if best_main_path.is_empty() or cand_branches.size() > best_branches.size():
			best_main_path = cand_main
			best_main_macro = _main_macro_path.duplicate()
			best_start_macro = _start_macro_cell
			best_branches = cand_branches
			best_occupied = occupied
		if cand_branches.size() >= branch_count:
			break

	main_path = best_main_path
	_main_macro_path = best_main_macro
	_start_macro_cell = best_start_macro
	branches = best_branches
	_barricade_seed = rng.randi()
	placed_obstacles = _generate_obstacles(rng, best_occupied) if fill_obstacles else []

	_rebuild_barricades()
	_rebuild_astar_graph()
	_rebuild_wall_colliders()
	_rebuild_tilemaps()
	_sync_exit_door()
	_redraw_obstacles()
	_redraw_barricades()
	_sync_branch_pickups()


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


## Updates which branch tips hold uncollected upgrades (branch_index -> UpgradeItemData)
## and which branches are active (open) for the current puzzle run.
## Inactive branches have their 2-cell entrances blocked off with junk barricades.
func set_upgrade_visual_state(available_branch_items: Dictionary, active_branch_indices: Array[int] = []) -> void:
	_has_upgrade_visual_state = true
	_available_branch_items = available_branch_items.duplicate()
	_active_branch_set.clear()
	if not active_branch_indices.is_empty():
		for b_idx: int in active_branch_indices:
			_active_branch_set[b_idx] = true
	else:
		for key_variant: Variant in available_branch_items.keys():
			_active_branch_set[int(key_variant)] = true
	_rebuild_barricades()
	_rebuild_astar_graph()
	_rebuild_wall_colliders()
	_redraw_barricades()
	_sync_branch_pickups()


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


## Converts a world-space position to its containing logical grid cell coordinate.
func world_to_cell(world_pos: Vector2) -> Vector2i:
	var active_size: float = maxf(1.0, float(cell_size))
	var local_pos: Vector2 = world_pos - grid_offset
	return Vector2i(
		int(floor(local_pos.x / active_size)),
		int(floor(local_pos.y / active_size))
	)


## Returns the world-space center of a 2x2 macro-cell block.
func macro_to_world_center(macro_cell: Vector2i) -> Vector2:
	var playable: Rect2i = get_playable_rect()
	var x0: int = playable.position.x + macro_cell.x * 3
	var y0: int = playable.position.y + macro_cell.y * 3
	return grid_offset + Vector2(float(x0 + 1) * float(cell_size), float(y0 + 1) * float(cell_size))


## Returns the starting world-space center of the player's 2x2 starting alcove.
func get_start_world_position() -> Vector2:
	if _main_macro_path.is_empty():
		return cell_to_world(get_start_player_cell())
	return macro_to_world_center(_start_macro_cell)


## Returns the world-space center of the given branch's 2x2 dead-end tip block.
func get_branch_tip_world_position(branch_index: int) -> Vector2:
	if branch_index < 0 or branch_index >= branches.size():
		return Vector2.ZERO
	var branch: Dictionary = branches[branch_index]
	if branch.has("tip_macro"):
		return macro_to_world_center(branch["tip_macro"] as Vector2i)
	var branch_cells: Array[Vector2i] = branch["cells"]
	if not branch_cells.is_empty():
		return cell_to_world(branch_cells[branch_cells.size() - 1])
	return Vector2.ZERO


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


## Returns the branch index if cell is inside the dead-end 2x2 tip of a branch, or -1 otherwise.
func get_branch_at_tip(cell: Vector2i) -> int:
	for i: int in range(branches.size()):
		var tip_cells: Array[Vector2i] = branches[i].get("tip_cells", []) as Array[Vector2i]
		if tip_cells.has(cell):
			return i
	return -1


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


func _ensure_branch_pickups_container() -> void:
	if _branch_pickups_container != null and is_instance_valid(_branch_pickups_container):
		return
	var container: Node2D = Node2D.new()
	container.name = "BranchPickups"
	add_child(container)
	_branch_pickups_container = container


func _sync_branch_pickups() -> void:
	_ensure_branch_pickups_container()
	if _branch_pickups_container == null or upgrade_pickup_scene == null or cell_size <= 0:
		return

	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor(cell_size)

	# Remove any pickups whose branch index no longer exists.
	var existing_keys: Array = _branch_pickups.keys()
	for key_variant: Variant in existing_keys:
		var idx: int = key_variant
		if idx < 0 or idx >= branches.size():
			var stale: UpgradePickup = _branch_pickups[idx] as UpgradePickup
			_branch_pickups.erase(idx)
			if stale != null and is_instance_valid(stale):
				stale.queue_free()

	for b_idx: int in range(branches.size()):
		var branch_cells: Array[Vector2i] = branches[b_idx]["cells"]
		var should_show: bool = false
		if not branch_cells.is_empty():
			if _has_upgrade_visual_state:
				should_show = _available_branch_items.get(b_idx, null) != null
			else:
				should_show = Engine.is_editor_hint() and b_idx == 0

		if not should_show:
			if _branch_pickups.has(b_idx):
				var old_pickup: UpgradePickup = _branch_pickups[b_idx] as UpgradePickup
				_branch_pickups.erase(b_idx)
				if old_pickup != null and is_instance_valid(old_pickup):
					old_pickup.queue_free()
			continue

		var tip_cells: Array[Vector2i] = branches[b_idx].get("tip_cells", []) as Array[Vector2i]
		var tip_cell: Vector2i = tip_cells[0] if not tip_cells.is_empty() else branch_cells[branch_cells.size() - 1]
		var tip_item: UpgradeItemData = _available_branch_items.get(b_idx, null) as UpgradeItemData
		var world_pos: Vector2 = get_branch_tip_world_position(b_idx)

		if _branch_pickups.has(b_idx):
			var current: UpgradePickup = _branch_pickups[b_idx] as UpgradePickup
			if current != null and is_instance_valid(current) and current.grid_cell == tip_cell and current.upgrade_data == tip_item:
				current.position = world_pos
				current.scale = Vector2(scale_factor, scale_factor)
				continue
			_branch_pickups.erase(b_idx)
			if current != null and is_instance_valid(current):
				current.queue_free()

		var pickup: UpgradePickup = upgrade_pickup_scene.instantiate() as UpgradePickup
		pickup.scale = Vector2(scale_factor, scale_factor)
		pickup.position = world_pos
		pickup.setup(tip_cell, tip_item)
		_branch_pickups_container.add_child(pickup)
		_branch_pickups[b_idx] = pickup


## Returns the set of branch indices that should remain open (unblocked) on the current puzzle.
## Includes all active branches plus any ancestor branch leading to an open sub-branch.
func _get_open_branches() -> Dictionary:
	var open_set: Dictionary = {}
	if not _has_upgrade_visual_state:
		if not branches.is_empty():
			open_set[0] = true
	else:
		for key_variant: Variant in _active_branch_set.keys():
			var idx: int = int(key_variant)
			if idx >= 0 and idx < branches.size():
				open_set[idx] = true

	# Ensure any parent branch leading to an open sub-branch stays open too.
	for key_variant: Variant in open_set.keys().duplicate():
		var parent_idx: int = int(branches[int(key_variant)].get("parent_branch", -1))
		while parent_idx >= 0 and parent_idx < branches.size():
			open_set[parent_idx] = true
			parent_idx = int(branches[parent_idx].get("parent_branch", -1))
	return open_set


func _ensure_barricade_drawer() -> void:
	if _barricade_drawer != null and is_instance_valid(_barricade_drawer):
		return
	var existing: Node2D = get_node_or_null(^"BarricadeDrawer") as Node2D
	if existing != null:
		_barricade_drawer = existing
	else:
		var drawer: Node2D = Node2D.new()
		drawer.name = "BarricadeDrawer"
		drawer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(drawer)
		_barricade_drawer = drawer
	if not _barricade_drawer.draw.is_connected(_on_barricade_drawer_draw):
		_barricade_drawer.draw.connect(_on_barricade_drawer_draw)


func _on_barricade_drawer_draw() -> void:
	if _barricade_drawer != null:
		_draw_obstacle_list(_barricade_drawer, placed_barricades)


func _redraw_barricades() -> void:
	if _barricade_drawer != null and is_instance_valid(_barricade_drawer):
		_barricade_drawer.queue_redraw()


func _draw_obstacle_list(canvas: CanvasItem, entries: Array[Dictionary]) -> void:
	if entries.is_empty() or cell_size <= 0:
		return
	var tile_f: float = float(cell_size)
	for entry: Dictionary in entries:
		var cell: Vector2i = entry["cell"]
		var fp: Vector2i = entry["footprint"]
		var tex: Texture2D = entry["texture"] as Texture2D
		var region: Rect2 = entry["region"]
		var flip_h: bool = bool(entry.get("flip_h", false))
		if tex == null:
			continue
		var draw_pos: Vector2 = grid_offset + Vector2(float(cell.x) * tile_f, float(cell.y) * tile_f)
		var draw_size: Vector2 = Vector2(float(fp.x) * tile_f, float(fp.y) * tile_f)
		if flip_h:
			canvas.draw_texture_rect_region(tex, Rect2(Vector2(draw_pos.x + draw_size.x, draw_pos.y), Vector2(-draw_size.x, draw_size.y)), region)
		else:
			canvas.draw_texture_rect_region(tex, Rect2(draw_pos, draw_size), region)


## Places random store objects or combinations of objects from _get_obstacle_tiers() across
## the entrance of every inactive branch so both entrance cells are completely blocked,
## staying strictly inside the blocked branch's 3x2 / 2x3 entrance zone.
func _rebuild_barricades() -> void:
	placed_barricades.clear()
	var open_branches: Dictionary = _get_open_branches()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _barricade_seed

	var all_defs: Array[Dictionary] = []
	for tier: Array in _get_obstacle_tiers():
		for def_variant: Variant in tier:
			all_defs.append(def_variant as Dictionary)

	for b_idx: int in range(branches.size()):
		if open_branches.has(b_idx):
			continue
		var branch: Dictionary = branches[b_idx]
		var entrance: Array[Vector2i] = branch.get("entrance_cells", []) as Array[Vector2i]
		var macro_cells: Array[Vector2i] = branch.get("macro_cells", []) as Array[Vector2i]
		if entrance.size() < 2 or macro_cells.is_empty():
			continue

		# Build the 6-cell entrance zone strictly inside this blocked branch (2 bridge + first 2x2 macro block).
		var avail_cells: Dictionary = {}
		for c: Vector2i in entrance:
			avail_cells[c] = true
		for c: Vector2i in _macro_to_cells(macro_cells[0]):
			avail_cells[c] = true

		# Keep placing random fitting objects until both entrance cells are covered.
		for target_cell: Vector2i in entrance:
			if not avail_cells.has(target_cell):
				continue
			var candidates: Array[Dictionary] = []
			for def: Dictionary in all_defs:
				var rel_cells: Array[Vector2i] = _get_obstacle_relative_cells(def)
				# Try every placement of this object whose relative cell covers target_cell.
				for rel: Vector2i in rel_cells:
					var origin: Vector2i = target_cell - rel
					if _can_place_obstacle(origin, rel_cells, avail_cells):
						candidates.append({
							"origin": origin,
							"def": def,
							"rel_cells": rel_cells,
						})
			if candidates.is_empty():
				continue
			var pick: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
			var origin: Vector2i = pick["origin"]
			var def: Dictionary = pick["def"]
			var rel_cells: Array[Vector2i] = pick["rel_cells"]
			_mark_obstacle_cells(origin, rel_cells, avail_cells)
			placed_barricades.append({
				"cell": origin,
				"footprint": def["footprint"],
				"flip_h": bool(def.get("flip_h", false)),
				"texture": def["texture"],
				"region": def["region"],
			})


func _rebuild_astar_graph() -> void:
	astar.clear()

	var open_branches: Dictionary = _get_open_branches()
	var walkable: Dictionary = {}
	for cell: Vector2i in main_path:
		walkable[cell] = true
	for b_idx: int in range(branches.size()):
		if not open_branches.has(b_idx):
			continue
		var branch_cells: Array[Vector2i] = branches[b_idx]["cells"]
		for cell: Vector2i in branch_cells:
			walkable[cell] = true

	for cell_variant: Variant in walkable.keys():
		var cell: Vector2i = cell_variant as Vector2i
		var point_id: int = cell_to_id(cell)
		astar.add_point(point_id, Vector2(cell))

	for cell_variant: Variant in walkable.keys():
		var cell: Vector2i = cell_variant as Vector2i
		var point_id: int = cell_to_id(cell)
		for dir: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
			var neighbor: Vector2i = cell + dir
			if walkable.has(neighbor):
				astar.connect_points(point_id, cell_to_id(neighbor), true)


func _ensure_wall_colliders_body() -> void:
	if _wall_colliders_body != null and is_instance_valid(_wall_colliders_body):
		return
	var existing: StaticBody2D = get_node_or_null(^"WallColliders") as StaticBody2D
	if existing != null:
		_wall_colliders_body = existing
		return
	var body: StaticBody2D = StaticBody2D.new()
	body.name = "WallColliders"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	_wall_colliders_body = body


func _rebuild_wall_colliders() -> void:
	_ensure_wall_colliders_body()
	if _wall_colliders_body == null or cell_size <= 0:
		return

	for child: Node in _wall_colliders_body.get_children():
		child.queue_free()

	var tile_f: float = float(cell_size)
	for row: int in range(grid_rows):
		var col: int = 0
		while col < grid_columns:
			if is_path_cell(Vector2i(col, row)):
				col += 1
				continue
			var run_start: int = col
			while col < grid_columns and not is_path_cell(Vector2i(col, row)):
				col += 1
			var run_len: int = col - run_start
			var shape_node: CollisionShape2D = CollisionShape2D.new()
			var rect: RectangleShape2D = RectangleShape2D.new()
			rect.size = Vector2(float(run_len) * tile_f, tile_f)
			shape_node.shape = rect
			shape_node.position = grid_offset + Vector2(
				(float(run_start) + float(run_len) * 0.5) * tile_f,
				(float(row) + 0.5) * tile_f
			)
			_wall_colliders_body.add_child(shape_node)


func _sync_tilemap_transforms() -> void:
	var layers: Array[TileMapLayer] = [floor_layer, path_layer]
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


## Builds a lookup dictionary mapping 8-bit 3x3 minimal terrain masks
## (N=1, E=2, S=4, W=8, NE=16, SE=32, SW=64, NW=128) to atlas coordinates.
func _build_autotile_lookup(tile_set: TileSet, source_id: int) -> Dictionary:
	var lookup: Dictionary = {}
	if tile_set == null or not tile_set.has_source(source_id):
		return lookup
	var atlas: TileSetAtlasSource = tile_set.get_source(source_id) as TileSetAtlasSource
	if atlas == null:
		return lookup

	for idx: int in range(atlas.get_tiles_count()):
		var coord: Vector2i = atlas.get_tile_id(idx)
		var data: TileData = atlas.get_tile_data(coord, 0)
		if data == null or data.terrain_set < 0 or data.terrain < 0:
			continue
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
		if data.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_TOP_RIGHT_CORNER) == t:
			mask |= 16
		if data.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_BOTTOM_RIGHT_CORNER) == t:
			mask |= 32
		if data.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_BOTTOM_LEFT_CORNER) == t:
			mask |= 64
		if data.get_terrain_peering_bit(TileSet.CELL_NEIGHBOR_TOP_LEFT_CORNER) == t:
			mask |= 128
		if not lookup.has(mask):
			lookup[mask] = coord

	return lookup


func _resolve_autotile_coord(lookup: Dictionary, full_mask: int) -> Vector2i:
	if lookup.has(full_mask):
		return lookup[full_mask] as Vector2i
	var cardinal: int = full_mask & 15
	if lookup.has(cardinal):
		return lookup[cardinal] as Vector2i
	return PATH_CARDINAL_MASK_TO_ATLAS[cardinal]


func _rebuild_path_layers() -> void:
	if path_layer == null:
		return
	path_layer.clear()

	var lit_source_id: int = _resolve_path_source_id(path_layer.tile_set)
	if lit_source_id == -1:
		return
	var lit_lookup: Dictionary = _build_autotile_lookup(path_layer.tile_set, lit_source_id)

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
		var n: bool = cell == door_cell or seen.has(cell + Vector2i.UP)
		var e: bool = seen.has(cell + Vector2i.RIGHT)
		var s: bool = seen.has(cell + Vector2i.DOWN)
		var w: bool = seen.has(cell + Vector2i.LEFT)
		var mask: int = 0
		if n:
			mask |= 1
		if e:
			mask |= 2
		if s:
			mask |= 4
		if w:
			mask |= 8
		if n and e and seen.has(cell + Vector2i(1, -1)):
			mask |= 16
		if s and e and seen.has(cell + Vector2i(1, 1)):
			mask |= 32
		if s and w and seen.has(cell + Vector2i(-1, 1)):
			mask |= 64
		if n and w and seen.has(cell + Vector2i(-1, -1)):
			mask |= 128

		path_layer.set_cell(cell, lit_source_id, _resolve_autotile_coord(lit_lookup, mask))


func _get_macro_grid_size() -> Vector2i:
	var playable: Rect2i = get_playable_rect()
	var mc: int = maxi(2, floori(float(playable.size.x + 1) / 3.0))
	var mr: int = maxi(2, floori(float(playable.size.y + 1) / 3.0))
	return Vector2i(mc, mr)


func _macro_to_cells(macro_cell: Vector2i) -> Array[Vector2i]:
	var playable: Rect2i = get_playable_rect()
	var x0: int = playable.position.x + macro_cell.x * 3
	var y0: int = playable.position.y + macro_cell.y * 3
	return [
		Vector2i(x0, y0),
		Vector2i(x0 + 1, y0),
		Vector2i(x0, y0 + 1),
		Vector2i(x0 + 1, y0 + 1),
	]


func _bridge_macro_cells(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var playable: Rect2i = get_playable_rect()
	if b.x == a.x + 1:
		var x: int = playable.position.x + a.x * 3 + 2
		var y0: int = playable.position.y + a.y * 3
		return [Vector2i(x, y0), Vector2i(x, y0 + 1)]
	if b.x == a.x - 1:
		var x: int = playable.position.x + b.x * 3 + 2
		var y0: int = playable.position.y + a.y * 3
		return [Vector2i(x, y0), Vector2i(x, y0 + 1)]
	if b.y == a.y + 1:
		var x0: int = playable.position.x + a.x * 3
		var y: int = playable.position.y + a.y * 3 + 2
		return [Vector2i(x0, y), Vector2i(x0 + 1, y)]
	if b.y == a.y - 1:
		var x0: int = playable.position.x + a.x * 3
		var y: int = playable.position.y + b.y * 3 + 2
		return [Vector2i(x0, y), Vector2i(x0 + 1, y)]
	return []


func _append_unique_cells(dest: Array[Vector2i], cells: Array[Vector2i], occupied: Dictionary) -> void:
	for c: Vector2i in cells:
		if not occupied.has(c):
			occupied[c] = true
			dest.append(c)


func _generate_main_path(rng: RandomNumberGenerator, occupied: Dictionary, used_macro: Dictionary) -> Array[Vector2i]:
	var playable: Rect2i = get_playable_rect()
	var macro_size: Vector2i = _get_macro_grid_size()
	var mc_count: int = macro_size.x
	var mr_count: int = macro_size.y
	var center_col: int = playable.position.x + floori(float(playable.size.x) * 0.5)
	var top_row: int = playable.position.y
	var door_cell: Vector2i = Vector2i(center_col, top_row - 1)

	var mid_left: int = floori(float(mc_count - 1) * 0.5)
	var mid_right: int = mini(mc_count - 1, mid_left + 1)

	# Start on a random bottom macro-column and wind upward to the top-center pair (mid_left, mid_right).
	var start_mc: int = rng.randi_range(0, mc_count - 1)
	_start_macro_cell = Vector2i(start_mc, mr_count - 1)
	var macro_path: Array[Vector2i] = [_start_macro_cell]
	var current: Vector2i = _start_macro_cell

	# Walk upward row by row, making 1-2 horizontal switchbacks while leaving room for up to 4 branches.
	var go_right: bool = start_mc <= mid_left if start_mc != mid_left else (rng.randi_range(0, 1) == 0)
	for row_idx: int in range(mr_count - 1, 0, -1):
		var target_mc: int = current.x
		if row_idx == mr_count - 1:
			# Optional short horizontal step on the bottom row.
			if rng.randi_range(0, 1) == 0:
				target_mc = clampi(current.x + (1 if go_right else -1), 0, mc_count - 1)
				go_right = not go_right
		elif row_idx == mr_count - 2:
			# Primary mid-level switchback sweep.
			var step_dist: int = rng.randi_range(1, 2)
			target_mc = clampi(current.x + (step_dist if go_right else -step_dist), 0, mc_count - 1)
			go_right = not go_right
		else:
			# Upper approach: align toward mid_left or mid_right.
			target_mc = mid_left if absi(current.x - mid_left) <= absi(current.x - mid_right) else mid_right

		while current.x != target_mc:
			current = Vector2i(current.x + signi(target_mc - current.x), current.y)
			macro_path.append(current)
		# Step up 1 macro-row.
		current = Vector2i(current.x, current.y - 1)
		macro_path.append(current)

	# Ensure top row spans both mid_left and mid_right so center_col (between them) is open under ExitDoor.
	var first_top_target: int = mid_left if absi(current.x - mid_left) <= absi(current.x - mid_right) else mid_right
	var second_top_target: int = mid_right if first_top_target == mid_left else mid_left
	while current.x != first_top_target:
		current = Vector2i(current.x + signi(first_top_target - current.x), 0)
		macro_path.append(current)
	while current.x != second_top_target:
		current = Vector2i(current.x + signi(second_top_target - current.x), 0)
		macro_path.append(current)

	_main_macro_path = macro_path
	for m: Vector2i in macro_path:
		used_macro[m] = true

	var path: Array[Vector2i] = []
	for i: int in range(macro_path.size()):
		if i > 0:
			_append_unique_cells(path, _bridge_macro_cells(macro_path[i - 1], macro_path[i]), occupied)
		_append_unique_cells(path, _macro_to_cells(macro_path[i]), occupied)

	# Connect the top-center ExitDoor directly to the top 2-wide corridor.
	_append_unique_cells(path, [Vector2i(center_col, top_row), door_cell], occupied)
	return path


func _generate_branches(rng: RandomNumberGenerator, occupied: Dictionary, used_macro: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if branch_count <= 0 or _main_macro_path.is_empty():
		return result

	var macro_size: Vector2i = _get_macro_grid_size()

	# Pass 1: Grow 2-wide dead-end branches off the main macro path.
	_try_add_macro_branches_from_main(rng, occupied, used_macro, result, macro_size)
	# Pass 2: Fallback sub-branches sprouting off existing branches' non-tip macro cells.
	if result.size() < branch_count:
		_try_add_macro_sub_branches(rng, occupied, used_macro, result, macro_size)

	return result


func _try_add_macro_branches_from_main(
	rng: RandomNumberGenerator,
	occupied: Dictionary,
	used_macro: Dictionary,
	result: Array[Dictionary],
	macro_size: Vector2i
) -> void:
	var candidates: Array[Vector2i] = _main_macro_path.duplicate()
	# Shuffle candidate macro junctions along the main path.
	for i: int in range(candidates.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Vector2i = candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = tmp

	for junction: Vector2i in candidates:
		if result.size() >= branch_count:
			break
		var target_steps: int = rng.randi_range(1, 2)
		var grown_macros: Array[Vector2i] = _try_grow_macro_branch(junction, target_steps, rng, used_macro, macro_size)
		if grown_macros.is_empty():
			continue
		var branch_cells: Array[Vector2i] = []
		var prev_m: Vector2i = junction
		for m: Vector2i in grown_macros:
			used_macro[m] = true
			_append_unique_cells(branch_cells, _bridge_macro_cells(prev_m, m), occupied)
			_append_unique_cells(branch_cells, _macro_to_cells(m), occupied)
			prev_m = m
		var tip_m: Vector2i = grown_macros[grown_macros.size() - 1]
		result.append({
			"junction_macro": junction,
			"parent_branch": -1,
			"parent_cell_index": -1,
			"macro_cells": grown_macros,
			"entrance_cells": _bridge_macro_cells(junction, grown_macros[0]),
			"tip_macro": tip_m,
			"tip_cells": _macro_to_cells(tip_m),
			"cells": branch_cells,
		})


func _try_add_macro_sub_branches(
	rng: RandomNumberGenerator,
	occupied: Dictionary,
	used_macro: Dictionary,
	result: Array[Dictionary],
	macro_size: Vector2i
) -> void:
	for b_idx: int in range(result.size()):
		if result.size() >= branch_count:
			break
		var parent_macros: Array[Vector2i] = result[b_idx].get("macro_cells", []) as Array[Vector2i]
		# Sprout off any non-tip macro cell of an existing branch.
		for m_idx: int in range(parent_macros.size() - 1):
			if result.size() >= branch_count:
				break
			var junction: Vector2i = parent_macros[m_idx]
			var grown_macros: Array[Vector2i] = _try_grow_macro_branch(junction, 1, rng, used_macro, macro_size)
			if grown_macros.is_empty():
				continue
			var branch_cells: Array[Vector2i] = []
			var prev_m: Vector2i = junction
			for m: Vector2i in grown_macros:
				used_macro[m] = true
				_append_unique_cells(branch_cells, _bridge_macro_cells(prev_m, m), occupied)
				_append_unique_cells(branch_cells, _macro_to_cells(m), occupied)
				prev_m = m
			var tip_m: Vector2i = grown_macros[grown_macros.size() - 1]
			var p_cells: Array[Vector2i] = result[b_idx]["cells"]
			result.append({
				"junction_macro": junction,
				"parent_branch": b_idx,
				"parent_cell_index": mini((m_idx + 1) * 6 - 1, p_cells.size() - 1),
				"macro_cells": grown_macros,
				"entrance_cells": _bridge_macro_cells(junction, grown_macros[0]),
				"tip_macro": tip_m,
				"tip_cells": _macro_to_cells(tip_m),
				"cells": branch_cells,
			})


func _try_grow_macro_branch(
	junction: Vector2i,
	target_steps: int,
	rng: RandomNumberGenerator,
	used_macro: Dictionary,
	macro_size: Vector2i
) -> Array[Vector2i]:
	var temp_used: Dictionary = used_macro.duplicate()
	var grown: Array[Vector2i] = []
	var current: Vector2i = junction

	for _step: int in range(target_steps):
		var dirs: Array[Vector2i] = []
		for d: Vector2i in CARDINAL_DIRECTIONS:
			var next_m: Vector2i = current + d
			if next_m.x < 0 or next_m.x >= macro_size.x or next_m.y < 0 or next_m.y >= macro_size.y:
				continue
			if temp_used.has(next_m):
				continue
			dirs.append(d)
		if dirs.is_empty():
			break
		var chosen: Vector2i = dirs[rng.randi_range(0, dirs.size() - 1)]
		current += chosen
		grown.append(current)
		temp_used[current] = true

	return grown


func _shuffle_int_array(arr: Array[int], rng: RandomNumberGenerator) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: int = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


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
