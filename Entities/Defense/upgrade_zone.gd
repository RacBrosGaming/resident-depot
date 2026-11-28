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
			_sync_zone_visuals()
			if Engine.is_editor_hint():
				_refresh_editor_preview()

## Header label text identifying this zone (e.g. "PLACEABLES" or "UPGRADES").
@export var zone_label: String = "UPGRADES":
	set(value):
		zone_label = value
		if is_node_ready():
			_sync_zone_visuals()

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

@onready var zone_sprite: Sprite2D = $ZoneSprite
@onready var label_node: Label = $ZoneLabel
@onready var pickups_container: Node2D = $Pickups

var _defense_grid: DefenseGrid = null
var _entity_scale: float = 1.0
var _staged_pickups: Dictionary = {}
var _spawn_order: Array[Vector2i] = []
var _starting_upgrades_spawned: bool = false
var _editor_previews: Array[UpgradePickup] = []


func _ready() -> void:
	_sync_zone_visuals()
	if Engine.is_editor_hint():
		_refresh_editor_preview()


## Binds this zone to a DefenseGrid and entity scale multiplier.
func configure(grid: DefenseGrid, entity_scale: float = 1.0) -> void:
	_defense_grid = grid
	_entity_scale = entity_scale
	_sync_zone_visuals()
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


## Spawns a single UpgradeItemData into the nearest open slot (or evicts the oldest slot if full).
func spawn_item(source_item: UpgradeItemData, blocked_cells: Dictionary = {}) -> UpgradePickup:
	if source_item == null or pickup_scene == null or _defense_grid == null or pickups_container == null:
		return null

	var zone_cells: Array[Vector2i] = get_zone_cells()
	if zone_cells.is_empty():
		return null

	var target_cell: Vector2i = _find_next_available_cell(zone_cells, blocked_cells)
	if target_cell == Vector2i(-1, -1):
		target_cell = _evict_oldest_pickup()
		if target_cell == Vector2i(-1, -1):
			return null

	var item_copy: UpgradeItemData = source_item.clone_item()
	var pickup: UpgradePickup = pickup_scene.instantiate() as UpgradePickup
	pickup.scale = Vector2(_entity_scale, _entity_scale)
	pickups_container.add_child(pickup)
	pickup.global_position = _defense_grid.cell_to_world(target_cell)
	pickup.setup(target_cell, item_copy)

	_staged_pickups[target_cell] = pickup
	_spawn_order.append(target_cell)
	upgrade_spawned.emit(target_cell, item_copy)
	return pickup


## Registers a pre-placed UpgradePickup into this zone, snapping it to its nearest grid cell.
func register_pickup(pickup: UpgradePickup) -> bool:
	if pickup == null or _defense_grid == null or pickups_container == null:
		return false

	var cell: Vector2i = _defense_grid.world_to_cell(pickup.global_position)
	if _staged_pickups.has(cell):
		return false

	if pickup.get_parent() != pickups_container:
		pickup.reparent(pickups_container, true)
	pickup.scale = Vector2(_entity_scale, _entity_scale)
	pickup.global_position = _defense_grid.cell_to_world(cell)
	if pickup.upgrade_data != null:
		pickup.setup(cell, pickup.upgrade_data.clone_item())
	else:
		pickup.grid_cell = cell

	_staged_pickups[cell] = pickup
	_spawn_order.append(cell)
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
	if _staged_pickups.has(direct_cell):
		var direct_dist_sq: float = world_pos.distance_squared_to(_defense_grid.cell_to_world(direct_cell))
		return { "cell": direct_cell, "dist_sq": direct_dist_sq }

	var best_dist_sq: float = max_radius_px * max_radius_px
	var found_cell: Vector2i = Vector2i(-1, -1)
	for cell_variant: Variant in _staged_pickups.keys():
		var cell: Vector2i = cell_variant
		var dist_sq: float = world_pos.distance_squared_to(_defense_grid.cell_to_world(cell))
		if dist_sq <= best_dist_sq:
			best_dist_sq = dist_sq
			found_cell = cell
	return { "cell": found_cell, "dist_sq": best_dist_sq }


## Removes and frees the staged pickup at cell, returning its UpgradeItemData (or null).
func take_pickup(cell: Vector2i) -> UpgradeItemData:
	if not _staged_pickups.has(cell):
		return null

	var pickup: UpgradePickup = _staged_pickups[cell] as UpgradePickup
	_staged_pickups.erase(cell)
	_spawn_order.erase(cell)
	if pickup == null or not is_instance_valid(pickup):
		return null

	var item_data: UpgradeItemData = pickup.upgrade_data
	pickup.queue_free()
	return item_data


func _find_next_available_cell(zone_cells: Array[Vector2i], blocked_cells: Dictionary) -> Vector2i:
	for cell: Vector2i in zone_cells:
		if not _staged_pickups.has(cell) and not blocked_cells.has(cell):
			return cell
	return Vector2i(-1, -1)


func _evict_oldest_pickup() -> Vector2i:
	while not _spawn_order.is_empty():
		var oldest_cell: Vector2i = _spawn_order.pop_front()
		if not _staged_pickups.has(oldest_cell):
			continue
		var oldest_pickup: UpgradePickup = _staged_pickups[oldest_cell] as UpgradePickup
		_staged_pickups.erase(oldest_cell)
		var evicted_data: UpgradeItemData = null
		if oldest_pickup != null and is_instance_valid(oldest_pickup):
			evicted_data = oldest_pickup.upgrade_data
			oldest_pickup.queue_free()
		upgrade_evicted.emit(oldest_cell, evicted_data)
		return oldest_cell
	return Vector2i(-1, -1)


func _collect_pickups(node: Node, out_pickups: Array[UpgradePickup]) -> void:
	for child: Node in node.get_children():
		if child is UpgradePickup:
			out_pickups.append(child as UpgradePickup)
		else:
			_collect_pickups(child, out_pickups)


func _sync_zone_visuals() -> void:
	var cell_px: float = float(_defense_grid.cell_size) if _defense_grid != null else float(GridConfig.get_shared().cell_size)
	var zone_px: Vector2 = Vector2(float(zone_size.x) * cell_px, float(zone_size.y) * cell_px)

	if label_node != null:
		label_node.text = zone_label
		var inv_scale: float = 1.0 / maxf(0.01, label_node.scale.x)
		label_node.offset_left = 0.0
		label_node.offset_right = zone_px.x * inv_scale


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

	var slot_positions: Array[Vector2] = _get_preview_slot_positions()
	if slot_positions.is_empty():
		return

	# Mirror runtime FIFO eviction so the editor preview matches what will appear at startup.
	var slot_items: Array[UpgradeItemData] = []
	slot_items.resize(slot_positions.size())
	var slot_order: Array[int] = []
	for item: UpgradeItemData in valid_items:
		var target_idx: int = -1
		for i: int in range(slot_items.size()):
			if slot_items[i] == null:
				target_idx = i
				break
		if target_idx == -1 and not slot_order.is_empty():
			target_idx = slot_order.pop_front()
		if target_idx == -1:
			break
		slot_items[target_idx] = item
		slot_order.append(target_idx)

	var scale_factor: float = _entity_scale if _defense_grid != null else GridConfig.get_shared().get_entity_scale_factor()
	for i: int in range(slot_items.size()):
		var item: UpgradeItemData = slot_items[i]
		if item == null:
			continue
		var preview: UpgradePickup = pickup_scene.instantiate() as UpgradePickup
		if preview == null:
			continue
		preview.name = "StartingPreview_%d" % i
		preview.scale = Vector2(scale_factor, scale_factor)
		pickups_container.add_child(preview)
		if _defense_grid != null:
			preview.global_position = slot_positions[i]
		else:
			preview.position = slot_positions[i]
		preview.setup(Vector2i(-1, -1), item)
		_editor_previews.append(preview)


func _get_preview_slot_positions() -> Array[Vector2]:
	var positions: Array[Vector2] = []
	if _defense_grid != null:
		for cell: Vector2i in get_zone_cells():
			positions.append(_defense_grid.cell_to_world(cell))
		return positions

	var cell_px: float = float(GridConfig.get_shared().cell_size)
	var half_px: float = cell_px * 0.5
	for dy: int in range(zone_size.y):
		for dx: int in range(zone_size.x):
			positions.append(Vector2(float(dx) * cell_px + half_px, float(dy) * cell_px + half_px))
	return positions
