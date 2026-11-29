@tool
class_name UpgradeZone
extends Node2D
## Reusable upgrade delivery bay on the defense side.
## Owns a grid-aligned rectangular footprint (zone_size in cells from its top-left position),
## spawns UpgradePickup crates closest to the exit door first, and evicts the oldest crate
## when full instead of overflowing.

## Emitted when a new upgrade pickup is spawned inside this zone.
signal upgrade_spawned(cell: Vector2i, item: UpgradeItemData)
## Emitted when the oldest upgrade pickup is evicted to make room for a new delivery.
signal upgrade_evicted(cell: Vector2i, item: UpgradeItemData)

## Footprint of this upgrade bay in grid cells (columns x rows) extending from this node's top-left position.
@export var zone_size: Vector2i = Vector2i(4, 2):
	set(value):
		zone_size = Vector2i(maxi(1, value.x), maxi(1, value.y))
		if is_node_ready():
			if Engine.is_editor_hint():
				_refresh_editor_preview()


## Scene instantiated for each delivered upgrade pickup crate.
@export var pickup_scene: PackedScene = preload("res://Entities/upgrade_pickup.tscn"):
	set(value):
		pickup_scene = value
		if Engine.is_editor_hint() and is_node_ready():
			_refresh_editor_preview()

## Upgrade items automatically spawned in this zone when the level starts (previewed live in the editor).
@export var starting_upgrades: Array[UpgradeItemData] = []:
	set(value):
		starting_upgrades = value
		if Engine.is_editor_hint() and is_node_ready():
			_refresh_editor_preview()

@onready var pickups_container: Node2D = $Pickups

var _defense_grid: DefenseGrid = null
var _entity_scale: float = 1.0
var _staged_pickups: Dictionary = {}
var _spawn_order: Array[UpgradePickup] = []
var _starting_upgrades_spawned: bool = false
var _editor_previews: Array[UpgradePickup] = []


func _ready() -> void:
	if Engine.is_editor_hint():
		_refresh_editor_preview()


## Binds this zone to a DefenseGrid and entity scale multiplier.
func configure(grid: DefenseGrid, entity_scale: float = 1.0) -> void:
	_defense_grid = grid
	_entity_scale = entity_scale
	if Engine.is_editor_hint():
		_refresh_editor_preview()


## Returns all buildable grid cells covered by this zone, sorted closest to the exit door first.
func get_zone_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if _defense_grid == null:
		return cells

	var half_cell: float = float(_defense_grid.cell_size) * 0.5
	var origin_cell: Vector2i = _defense_grid.world_to_cell(global_position + Vector2(half_cell, half_cell))

	for dy: int in range(zone_size.y):
		for dx: int in range(zone_size.x):
			var cand: Vector2i = origin_cell + Vector2i(dx, dy)
			if _defense_grid.is_buildable_cell(cand):
				cells.append(cand)

	var door: Vector2i = _defense_grid.exit_cell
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


## Returns true if this zone contains the given grid cell.
func has_cell(cell: Vector2i) -> bool:
	return get_zone_cells().has(cell)


## Returns true if an UpgradePickup is currently staged at the given cell in this zone.
func has_pickup_at(cell: Vector2i) -> bool:
	return _staged_pickups.has(cell)


## Returns the UpgradePickup staged at the given cell, or null if empty.
func get_pickup_at(cell: Vector2i) -> UpgradePickup:
	return _staged_pickups.get(cell, null) as UpgradePickup


## Returns true if this zone has at least one candidate footprint where source_item can fit (with or without eviction).
func can_fit_item(source_item: UpgradeItemData, blocked_cells: Dictionary = {}) -> bool:
	if source_item == null or _defense_grid == null:
		return false
	var zone_cells: Array[Vector2i] = get_zone_cells()
	if zone_cells.is_empty():
		return false
	return not _get_candidate_origins(zone_cells, source_item.get_footprint_size(), blocked_cells).is_empty()


## Returns true if this zone has an open footprint for source_item without evicting any existing pickups.
func has_free_space_for(source_item: UpgradeItemData, blocked_cells: Dictionary = {}) -> bool:
	if source_item == null or _defense_grid == null:
		return false
	var zone_cells: Array[Vector2i] = get_zone_cells()
	if zone_cells.is_empty():
		return false
	var fp: Vector2i = source_item.get_footprint_size()
	var candidates: Array[Vector2i] = _get_candidate_origins(zone_cells, fp, blocked_cells)
	if candidates.is_empty():
		return false
	return _find_free_origin(candidates, fp) != Vector2i(-1, -1)


## Spawns starting_upgrades into this zone once at runtime. Returns the number of pickups spawned.
func spawn_starting_upgrades(blocked_cells: Dictionary = {}) -> int:
	if Engine.is_editor_hint() or _starting_upgrades_spawned or starting_upgrades.is_empty():
		return 0
	_starting_upgrades_spawned = true
	return spawn_items(starting_upgrades, blocked_cells)


## Spawns each item in the array into this zone. When full, evicts the oldest staged pickup
## and places the new item in its freed cell. Returns the number of pickups spawned.
func spawn_items(items: Array[UpgradeItemData], blocked_cells: Dictionary = {}) -> int:
	var spawned: int = 0
	for source_item: UpgradeItemData in items:
		if source_item == null:
			continue
		if spawn_item(source_item, blocked_cells) != null:
			spawned += 1
	return spawned


## Spawns a single UpgradeItemData into the nearest open slot (or evicts oldest crates FIFO if full).
func spawn_item(source_item: UpgradeItemData, blocked_cells: Dictionary = {}) -> UpgradePickup:
	if source_item == null or pickup_scene == null or _defense_grid == null or pickups_container == null:
		return null

	var zone_cells: Array[Vector2i] = get_zone_cells()
	if zone_cells.is_empty():
		return null

	var fp: Vector2i = source_item.get_footprint_size()
	var candidates: Array[Vector2i] = _get_candidate_origins(zone_cells, fp, blocked_cells)
	if candidates.is_empty():
		return null

	var target_origin: Vector2i = _find_free_origin(candidates, fp)
	while target_origin == Vector2i(-1, -1):
		if not _evict_oldest_pickup():
			return null
		target_origin = _find_free_origin(candidates, fp)

	var item_copy: UpgradeItemData = source_item.clone_item()
	var fp_cells: Array[Vector2i] = _defense_grid.get_footprint_cells(target_origin, fp)
	var pickup: UpgradePickup = pickup_scene.instantiate() as UpgradePickup
	pickup.scale = Vector2(_entity_scale, _entity_scale)
	pickups_container.add_child(pickup)
	pickup.global_position = _defense_grid.footprint_to_world(target_origin, fp)
	pickup.occupied_cells = fp_cells
	pickup.setup(target_origin, item_copy)

	for cell: Vector2i in fp_cells:
		_staged_pickups[cell] = pickup
	_spawn_order.append(pickup)
	upgrade_spawned.emit(target_origin, item_copy)
	return pickup


## Registers a pre-placed UpgradePickup into this zone, snapping it to its nearest grid cell/footprint.
func register_pickup(pickup: UpgradePickup) -> bool:
	if pickup == null or _defense_grid == null or pickups_container == null:
		return false

	var fp: Vector2i = pickup.upgrade_data.get_footprint_size() if pickup.upgrade_data != null else Vector2i.ONE
	var origin: Vector2i = _defense_grid.find_best_footprint_origin(pickup.global_position, fp)
	var fp_cells: Array[Vector2i] = _defense_grid.get_footprint_cells(origin, fp)
	for cell: Vector2i in fp_cells:
		if _staged_pickups.has(cell):
			return false

	if pickup.get_parent() != pickups_container:
		pickup.reparent(pickups_container, true)
	pickup.scale = Vector2(_entity_scale, _entity_scale)
	pickup.global_position = _defense_grid.footprint_to_world(origin, fp)
	pickup.occupied_cells = fp_cells
	if pickup.upgrade_data != null:
		pickup.setup(origin, pickup.upgrade_data.clone_item())
	else:
		pickup.grid_cell = origin

	for cell: Vector2i in fp_cells:
		_staged_pickups[cell] = pickup
	_spawn_order.append(pickup)
	return true


## Scans direct/nested UpgradePickup children placed inside this zone in the editor and registers them.
func register_preplaced_pickups() -> void:
	var found: Array[UpgradePickup] = []
	_collect_pickups(self, found)
	for pickup: UpgradePickup in found:
		if not _staged_pickups.values().has(pickup):
			register_pickup(pickup)


## Finds the closest staged pickup cell in this zone within max_radius_px of world_pos.
## Returns { "cell": Vector2i, "dist_sq": float } with cell == Vector2i(-1, -1) if none found.
func find_nearest_pickup(world_pos: Vector2, max_radius_px: float) -> Dictionary:
	if _staged_pickups.is_empty() or _defense_grid == null:
		return { "cell": Vector2i(-1, -1), "dist_sq": INF }

	var direct_cell: Vector2i = _defense_grid.world_to_cell(world_pos)
	if _staged_pickups.has(direct_cell) and _is_pickup_pickable(_staged_pickups[direct_cell] as UpgradePickup):
		var direct_dist_sq: float = world_pos.distance_squared_to(_defense_grid.cell_to_world(direct_cell))
		return { "cell": direct_cell, "dist_sq": direct_dist_sq }

	var best_dist_sq: float = max_radius_px * max_radius_px
	var found_cell: Vector2i = Vector2i(-1, -1)
	for cell_variant: Variant in _staged_pickups.keys():
		var cell: Vector2i = cell_variant
		if not _is_pickup_pickable(_staged_pickups[cell] as UpgradePickup):
			continue
		var dist_sq: float = world_pos.distance_squared_to(_defense_grid.cell_to_world(cell))
		if dist_sq <= best_dist_sq:
			best_dist_sq = dist_sq
			found_cell = cell
	return { "cell": found_cell, "dist_sq": best_dist_sq }


func _is_pickup_pickable(pickup: UpgradePickup) -> bool:
	if pickup == null or not is_instance_valid(pickup):
		return false
	if pickup.upgrade_data != null and not pickup.upgrade_data.can_pickup:
		return false
	return true


## Removes and frees the staged pickup at cell, returning its UpgradeItemData (or null).
func take_pickup(cell: Vector2i) -> UpgradeItemData:
	if not _staged_pickups.has(cell):
		return null

	var pickup: UpgradePickup = _staged_pickups[cell] as UpgradePickup
	_unregister_pickup(pickup, cell)
	if pickup == null or not is_instance_valid(pickup):
		return null

	var item_data: UpgradeItemData = pickup.upgrade_data
	pickup.queue_free()
	return item_data


func _unregister_pickup(pickup: UpgradePickup, fallback_cell: Vector2i = Vector2i(-1, -1)) -> void:
	if pickup != null and is_instance_valid(pickup):
		for occ: Vector2i in pickup.occupied_cells:
			if _staged_pickups.get(occ, null) == pickup:
				_staged_pickups.erase(occ)
		_spawn_order.erase(pickup)
	if fallback_cell != Vector2i(-1, -1) and _staged_pickups.get(fallback_cell, null) == pickup:
		_staged_pickups.erase(fallback_cell)


func _get_candidate_origins(zone_cells: Array[Vector2i], footprint: Vector2i, blocked_cells: Dictionary) -> Array[Vector2i]:
	var cell_set: Dictionary = {}
	for c: Vector2i in zone_cells:
		cell_set[c] = true

	var origins: Array[Vector2i] = []
	for origin: Vector2i in zone_cells:
		var fits: bool = true
		for c: Vector2i in _defense_grid.get_footprint_cells(origin, footprint):
			if not cell_set.has(c) or blocked_cells.has(c):
				fits = false
				break
		if fits:
			origins.append(origin)

	var door_pos: Vector2 = _defense_grid.cell_to_world(_defense_grid.exit_cell)
	origins.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da: float = _defense_grid.footprint_to_world(a, footprint).distance_squared_to(door_pos)
		var db: float = _defense_grid.footprint_to_world(b, footprint).distance_squared_to(door_pos)
		if not is_equal_approx(da, db):
			return da < db
		if a.y != b.y:
			return a.y > b.y
		return a.x < b.x
	)
	return origins


func _find_free_origin(candidates: Array[Vector2i], footprint: Vector2i) -> Vector2i:
	for origin: Vector2i in candidates:
		var free: bool = true
		for c: Vector2i in _defense_grid.get_footprint_cells(origin, footprint):
			if _staged_pickups.has(c):
				free = false
				break
		if free:
			return origin
	return Vector2i(-1, -1)


func _evict_oldest_pickup() -> bool:
	while not _spawn_order.is_empty():
		var oldest: UpgradePickup = _spawn_order.pop_front()
		if oldest == null or not is_instance_valid(oldest):
			continue
		var anchor_cell: Vector2i = oldest.grid_cell
		_unregister_pickup(oldest, anchor_cell)
		var evicted_data: UpgradeItemData = oldest.upgrade_data
		oldest.queue_free()
		upgrade_evicted.emit(anchor_cell, evicted_data)
		return true
	return false


func _collect_pickups(node: Node, out_pickups: Array[UpgradePickup]) -> void:
	for child: Node in node.get_children():
		if child is UpgradePickup:
			out_pickups.append(child as UpgradePickup)
		else:
			_collect_pickups(child, out_pickups)


func _clear_editor_previews() -> void:
	for preview: UpgradePickup in _editor_previews:
		if preview != null and is_instance_valid(preview):
			if preview.get_parent() != null:
				preview.get_parent().remove_child(preview)
			preview.queue_free()
	_editor_previews.clear()


func _refresh_editor_preview() -> void:
	if not Engine.is_editor_hint() or pickups_container == null:
		return

	_clear_editor_previews()
	if pickup_scene == null or starting_upgrades.is_empty():
		return

	var valid_items: Array[UpgradeItemData] = []
	for item: UpgradeItemData in starting_upgrades:
		if item != null:
			valid_items.append(item)
	if valid_items.is_empty():
		return

	var preview_cells: Array[Vector2i] = _get_preview_cells()
	if preview_cells.is_empty():
		return

	var cell_set: Dictionary = {}
	for c: Vector2i in preview_cells:
		cell_set[c] = true

	# Mirror runtime multi-cell + FIFO eviction so the editor preview matches startup.
	var occupied: Dictionary = {}
	var placed_entries: Array[Dictionary] = []
	for item: UpgradeItemData in valid_items:
		var fp: Vector2i = item.get_footprint_size()
		var candidates: Array[Vector2i] = _get_preview_candidate_origins(preview_cells, cell_set, fp)
		if candidates.is_empty():
			continue

		var target_origin: Vector2i = _find_free_preview_origin(candidates, fp, occupied)
		while target_origin == Vector2i(-1, -1) and not placed_entries.is_empty():
			var evicted: Dictionary = placed_entries.pop_front()
			var evicted_cells: Array[Vector2i] = evicted["cells"]
			for ec: Vector2i in evicted_cells:
				occupied.erase(ec)
			target_origin = _find_free_preview_origin(candidates, fp, occupied)
		if target_origin == Vector2i(-1, -1):
			continue

		var fp_cells: Array[Vector2i] = _build_footprint_cells(target_origin, fp)
		for fc: Vector2i in fp_cells:
			occupied[fc] = true
		placed_entries.append({
			"item": item,
			"origin": target_origin,
			"fp": fp,
			"cells": fp_cells,
		})

	var scale_factor: float = _entity_scale if _defense_grid != null else GridConfig.get_shared().get_entity_scale_factor()
	for i: int in range(placed_entries.size()):
		var entry: Dictionary = placed_entries[i]
		var item: UpgradeItemData = entry["item"] as UpgradeItemData
		var origin: Vector2i = entry["origin"]
		var fp: Vector2i = entry["fp"]
		var preview: UpgradePickup = pickup_scene.instantiate() as UpgradePickup
		if preview == null:
			continue
		preview.name = "StartingPreview_%d" % i
		preview.scale = Vector2(scale_factor, scale_factor)
		pickups_container.add_child(preview)
		if _defense_grid != null:
			preview.global_position = _defense_grid.footprint_to_world(origin, fp)
		else:
			preview.position = _preview_cell_to_local(origin, fp)
		preview.setup(Vector2i(-1, -1), item)
		_editor_previews.append(preview)


func _get_preview_cells() -> Array[Vector2i]:
	if _defense_grid != null:
		return get_zone_cells()
	var cells: Array[Vector2i] = []
	for dy: int in range(zone_size.y):
		for dx: int in range(zone_size.x):
			cells.append(Vector2i(dx, dy))
	return cells


func _build_footprint_cells(origin: Vector2i, fp: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for dy: int in range(maxi(1, fp.y)):
		for dx: int in range(maxi(1, fp.x)):
			cells.append(origin + Vector2i(dx, dy))
	return cells


func _preview_cell_to_local(origin: Vector2i, fp: Vector2i) -> Vector2:
	var cell_px: float = float(GridConfig.get_shared().cell_size)
	return Vector2(
		(float(origin.x) + float(maxi(1, fp.x)) * 0.5) * cell_px,
		(float(origin.y) + float(maxi(1, fp.y)) * 0.5) * cell_px
	)


func _get_preview_candidate_origins(cells: Array[Vector2i], cell_set: Dictionary, fp: Vector2i) -> Array[Vector2i]:
	if _defense_grid != null:
		return _get_candidate_origins(cells, fp, {})
	var origins: Array[Vector2i] = []
	for origin: Vector2i in cells:
		var fits: bool = true
		for c: Vector2i in _build_footprint_cells(origin, fp):
			if not cell_set.has(c):
				fits = false
				break
		if fits:
			origins.append(origin)
	return origins


func _find_free_preview_origin(candidates: Array[Vector2i], fp: Vector2i, occupied: Dictionary) -> Vector2i:
	for origin: Vector2i in candidates:
		var free: bool = true
		for c: Vector2i in _build_footprint_cells(origin, fp):
			if occupied.has(c):
				free = false
				break
		if free:
			return origin
	return Vector2i(-1, -1)
