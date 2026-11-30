class_name DefensePlacementController
extends Node
## Manages defense-side item carrying, tower/trap placement & Lv1-Lv5 merging,
## Break Mode tower dismantling, ghost previews, focus highlights, and PlacementOverlay.
## Emits projectile_fired and consumable_picked_up upward to DefenseLevel.

## Emitted when any placed tower fires a projectile or zap arc.
signal projectile_fired(projectile_scene: PackedScene, attack_data: AttackData, muzzle_pos: Vector2, direction: Vector2)
## Emitted when the player picks up or uses an UpgradeConsumableData item.
signal consumable_used(upgrade: UpgradeConsumableData)

const PREVIEW_VALID_MODULATE: Color = Color(0.78, 1.0, 0.88, 0.5)
const PREVIEW_UPGRADE_MODULATE: Color = Color(0.55, 0.9, 1.0, 0.65)
const PREVIEW_BLOCKED_MODULATE: Color = Color(1.0, 0.35, 0.35, 0.45)
const BREAK_ALL_HIGHLIGHT_COLOR: Color = Color(1.0, 0.52, 0.28, 0.72)
const BREAK_FOCUS_COLOR: Color = Color(1.0, 0.22, 0.22, 1.0)
const UPGRADE_ALL_HIGHLIGHT_COLOR: Color = Color(0.35, 0.82, 0.95, 0.65)
const UPGRADE_FOCUS_COLOR: Color = Color(0.45, 0.96, 1.0, 1.0)

## Typed placement classification replacing untyped Dictionaries.
class PlacementEval extends RefCounted:
	enum Mode {
		HIDDEN,
		PLACE,
		UPGRADE,
		BLOCKED,
	}

	var mode: Mode = Mode.HIDDEN
	var origin: Vector2i = Vector2i(-1, -1)
	var cells: Array[Vector2i] = []
	var world_pos: Vector2 = Vector2.ZERO
	var existing: Tower = null

## Scene instantiated when placing defense towers.
@export var tower_scene: PackedScene = preload("res://defense/towers/tower.tscn")
## Scene instantiated for sunken-path spike traps and entrance barricades.
@export var trap_scene: PackedScene = preload("res://defense/defense_trap.tscn")
## Maximum distance in pixels from the player to pick up a delivery box or target a tower.
@export_range(12.0, 96.0, 2.0) var tower_pickup_radius: float = 28.0
## Maximum reach in grid cells for placing traps onto adjacent path/entrance cells.
@export_range(1.0, 3.0, 0.1) var trap_placement_reach_cells: float = 1.65

## Single-item inventory slot currently carried by DefensePlayer (null when empty).
var carried_item: UpgradeItemData = null
## Map of occupied grid cell -> placed Tower.
var placed_towers: Dictionary = {}
## Map of occupied grid cell -> placed DefenseTrap.
var placed_traps: Dictionary = {}

var _grid: DefenseGrid = null
var _player: DefensePlayer = null
var _placement_overlay: PlacementOverlay = null
var _world_entities: Node2D = null
var _towers_container: Node2D = null
var _upgrade_zones: Array[UpgradeZone] = []
var _trash_bin: TrashBin = null
var _entity_scale: float = 1.0

var _tower_preview: Tower = null
var _preview_tower_data: TowerData = null
var _trap_preview: DefenseTrap = null
var _preview_trap_item: UpgradeTrapData = null
var _focused_node: Node = null


## Binds this controller to the active DefenseLevel scene nodes and creates ghost previews.
func setup(
	grid: DefenseGrid,
	player: DefensePlayer,
	overlay: PlacementOverlay,
	world_entities: Node2D,
	towers_container: Node2D,
	upgrade_zones: Array[UpgradeZone],
	entity_scale: float,
	trash_bin: TrashBin = null
) -> void:
	_grid = grid
	_player = player
	_placement_overlay = overlay
	_world_entities = world_entities
	_towers_container = towers_container
	_upgrade_zones = upgrade_zones
	_trash_bin = trash_bin
	_entity_scale = entity_scale

	_create_placement_previews()
	_set_carried_item(null)

	if _player != null:
		if not _player.interact_requested.is_connected(_on_player_interact_requested):
			_player.interact_requested.connect(_on_player_interact_requested)
		if not _player.attack_requested.is_connected(_on_player_attack_requested):
			_player.attack_requested.connect(_on_player_attack_requested)
		if not _player.break_mode_changed.is_connected(_on_player_break_mode_changed):
			_player.break_mode_changed.connect(_on_player_break_mode_changed)
		if not _player.break_requested.is_connected(_on_player_break_requested):
			_player.break_requested.connect(_on_player_break_requested)
		if not _player.break_action_requested.is_connected(_on_player_break_action_requested):
			_player.break_action_requested.connect(_on_player_break_action_requested)


func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or _player == null or _grid == null:
		return
	_update_placement_previews()


func _create_placement_previews() -> void:
	if tower_scene != null and _towers_container != null and _tower_preview == null:
		var preview: Tower = tower_scene.instantiate() as Tower
		preview.name = "TowerPlacementPreview"
		preview.scale = Vector2(_entity_scale, _entity_scale)
		preview.set_preview_mode(true)
		preview.visible = false
		_towers_container.add_child(preview)
		_tower_preview = preview

	if trap_scene != null and _world_entities != null and _trap_preview == null:
		var trap_prev: DefenseTrap = trap_scene.instantiate() as DefenseTrap
		trap_prev.name = "TrapPlacementPreview"
		trap_prev.scale = Vector2(_entity_scale, _entity_scale)
		trap_prev.set_preview_mode(true)
		trap_prev.visible = false
		_world_entities.add_child(trap_prev)
		_trap_preview = trap_prev


func _set_carried_item(item: UpgradeItemData) -> void:
	carried_item = item
	if _player != null:
		_player.set_carried_item_display(carried_item)
	_refresh_carried_item_overlay()


func _set_focused_node(node: Node, focus_color: Color = Color.WHITE) -> void:
	if _focused_node != null and _focused_node != node and is_instance_valid(_focused_node):
		FocusHighlightComponent.set_on_node(_focused_node, false)
	_focused_node = node
	if _focused_node != null and is_instance_valid(_focused_node):
		FocusHighlightComponent.set_on_node(_focused_node, true, focus_color)


func _update_placement_previews() -> void:
	if _player.is_jumping():
		if _tower_preview != null:
			_tower_preview.visible = false
		if _trap_preview != null:
			_trap_preview.visible = false
		_set_focused_node(null)
		_update_trash_bin_highlight(carried_item != null, false)
		if _player.is_break_mode():
			_update_break_mode_highlights(true, null)
		elif carried_item is TowerData:
			_update_upgrade_tower_highlights(carried_item as TowerData, null)
		return

	if carried_item == null:
		if _tower_preview != null:
			_tower_preview.visible = false
		if _trap_preview != null:
			_trap_preview.visible = false
		_update_trash_bin_highlight(false)
		if _player.is_break_mode():
			_set_focused_node(null)
			_update_break_mode_highlights(true, _find_nearby_tower(_player.global_position))
			return
		var nearby: Dictionary = _find_nearby_pickup(_player.global_position)
		var pickup_zone: UpgradeZone = nearby["zone"] as UpgradeZone
		var pickup_cell: Vector2i = nearby["cell"]
		var pickup: UpgradePickup = pickup_zone.get_pickup_at(pickup_cell) if pickup_zone != null else null
		if pickup != null and is_instance_valid(pickup):
			var focus_color: Color = pickup.upgrade_data.accent_color if pickup.upgrade_data != null else Color.WHITE
			_set_focused_node(pickup, focus_color)
		else:
			_set_focused_node(null)
		return

	var targeting_bin: bool = _is_near_trash_bin(_player.global_position)
	_update_trash_bin_highlight(true, targeting_bin)
	if targeting_bin:
		if _tower_preview != null:
			_tower_preview.visible = false
		if _trap_preview != null:
			_trap_preview.visible = false
		_set_focused_node(null)
		if carried_item is TowerData:
			_update_upgrade_tower_highlights(carried_item as TowerData, null)
		return

	if carried_item is TowerData and _tower_preview != null:
		var t_data: TowerData = carried_item as TowerData
		if _trap_preview != null:
			_trap_preview.visible = false
		var eval: PlacementEval = _evaluate_tower_placement(_player.global_position, t_data)
		if eval.mode == PlacementEval.Mode.HIDDEN:
			_tower_preview.visible = false
			_set_focused_node(null)
			_update_upgrade_tower_highlights(t_data, null)
			return
		if t_data != _preview_tower_data:
			_preview_tower_data = t_data
			_tower_preview.apply_tower_data(t_data)
		_tower_preview.scale = Vector2(_entity_scale, _entity_scale)
		_tower_preview.global_position = eval.world_pos
		_set_focused_node(null)
		if eval.mode == PlacementEval.Mode.UPGRADE:
			_tower_preview.modulate = PREVIEW_UPGRADE_MODULATE
			_update_upgrade_tower_highlights(t_data, eval.existing)
		elif eval.mode == PlacementEval.Mode.PLACE:
			_tower_preview.modulate = PREVIEW_VALID_MODULATE
			_update_upgrade_tower_highlights(t_data, null)
		else:
			_tower_preview.modulate = PREVIEW_BLOCKED_MODULATE
			_update_upgrade_tower_highlights(t_data, null)
		_tower_preview.visible = true
		return

	if _tower_preview != null:
		_tower_preview.visible = false
	_set_focused_node(null)

	if carried_item is UpgradeTrapData and _trap_preview != null:
		var trap_item: UpgradeTrapData = carried_item as UpgradeTrapData
		var target_cell: Vector2i = _find_target_trap_cell(_player.global_position, trap_item.placement_type)
		if target_cell == Vector2i(-1, -1):
			_trap_preview.visible = false
			return
		if trap_item != _preview_trap_item:
			_preview_trap_item = trap_item
			_trap_preview.setup(target_cell, trap_item)
		_trap_preview.scale = Vector2(_entity_scale, _entity_scale)
		_trap_preview.global_position = _grid.sunken_cell_to_world(target_cell)
		_trap_preview.modulate = PREVIEW_BLOCKED_MODULATE if placed_traps.has(target_cell) else PREVIEW_VALID_MODULATE
		_trap_preview.visible = true
		return

	if _trap_preview != null:
		_trap_preview.visible = false


func _on_player_interact_requested(world_pos: Vector2) -> void:
	if carried_item != null:
		_handle_use_carried_item(world_pos)
	else:
		_handle_pickup_item(world_pos)


func _handle_use_carried_item(world_pos: Vector2) -> void:
	if _is_near_trash_bin(world_pos):
		var discarded: UpgradeItemData = carried_item
		_set_carried_item(null)
		_trash_bin.discard_item(discarded)
		return

	if carried_item is TowerData:
		_handle_place_or_upgrade_tower(world_pos, carried_item as TowerData)
	elif carried_item is UpgradeTrapData:
		_handle_place_trap(world_pos, carried_item as UpgradeTrapData)
	elif carried_item is UpgradeConsumableData:
		var consumable: UpgradeConsumableData = carried_item as UpgradeConsumableData
		_set_carried_item(null)
		consumable_used.emit(consumable)


func _handle_place_or_upgrade_tower(world_pos: Vector2, t_data: TowerData) -> void:
	if tower_scene == null or t_data == null or _towers_container == null:
		return

	var eval: PlacementEval = _evaluate_tower_placement(world_pos, t_data)
	if eval.mode != PlacementEval.Mode.PLACE and eval.mode != PlacementEval.Mode.UPGRADE:
		return

	if eval.mode == PlacementEval.Mode.UPGRADE:
		if eval.existing != null and is_instance_valid(eval.existing):
			if eval.existing.apply_upgrade(t_data):
				_set_carried_item(null)
		return

	var tower: Tower = tower_scene.instantiate() as Tower
	tower.grid_cell = eval.origin
	tower.scale = Vector2(_entity_scale, _entity_scale)
	tower.global_position = eval.world_pos
	tower.tower_data = t_data
	tower.projectile_fired.connect(_on_tower_projectile_fired)
	tower.tower_broken.connect(_on_tower_broken)
	_towers_container.add_child(tower)

	tower.occupied_cells = eval.cells.duplicate()
	for cell: Vector2i in eval.cells:
		placed_towers[cell] = tower
	_set_carried_item(null)


func _evaluate_tower_placement(world_pos: Vector2, t_data: TowerData) -> PlacementEval:
	var hidden: PlacementEval = PlacementEval.new()
	if _grid == null or t_data == null:
		return hidden

	var anchor_cell: Vector2i = _grid.world_to_cell(world_pos)
	if not _grid.is_buildable_cell(anchor_cell):
		return hidden

	var fp: Vector2i = t_data.get_footprint_size()
	var best_origin: Vector2i = _grid.find_best_footprint_origin(
		world_pos,
		fp,
		func(cand: Vector2i) -> bool:
			var check: PlacementEval = _classify_tower_origin(cand, t_data)
			return check.mode == PlacementEval.Mode.PLACE or check.mode == PlacementEval.Mode.UPGRADE
	)
	return _classify_tower_origin(best_origin, t_data)


func _classify_tower_origin(origin: Vector2i, t_data: TowerData) -> PlacementEval:
	var eval: PlacementEval = PlacementEval.new()
	var fp: Vector2i = t_data.get_footprint_size()
	eval.origin = origin
	eval.cells = _grid.get_footprint_cells(origin, fp)
	eval.world_pos = _grid.footprint_to_world(origin, fp)

	var overlapping: Array[Tower] = []
	var all_tower_buildable: bool = true
	for cell: Vector2i in eval.cells:
		if not _grid.is_tower_buildable_cell(cell) or _has_staged_pickup_at(cell):
			all_tower_buildable = false
		if placed_towers.has(cell):
			var t: Tower = placed_towers[cell] as Tower
			if t != null and is_instance_valid(t) and not overlapping.has(t):
				overlapping.append(t)

	if overlapping.is_empty():
		eval.mode = PlacementEval.Mode.PLACE if all_tower_buildable else PlacementEval.Mode.BLOCKED
		return eval

	if overlapping.size() == 1 and all_tower_buildable:
		var existing: Tower = overlapping[0]
		if existing.can_merge_with(t_data):
			var existing_cells: Array[Vector2i] = existing.occupied_cells
			if existing_cells.is_empty():
				existing_cells = [existing.grid_cell]
			var exact_footprint: bool = (existing_cells.size() == eval.cells.size())
			if exact_footprint:
				for ec: Vector2i in existing_cells:
					if not eval.cells.has(ec):
						exact_footprint = false
						break
			if exact_footprint:
				eval.mode = PlacementEval.Mode.UPGRADE
				eval.origin = existing.grid_cell
				eval.existing = existing
				return eval

	eval.mode = PlacementEval.Mode.BLOCKED
	return eval


func _handle_place_trap(world_pos: Vector2, trap_item: UpgradeTrapData) -> void:
	if trap_scene == null or trap_item == null or _world_entities == null:
		return

	var target_cell: Vector2i = _find_target_trap_cell(world_pos, trap_item.placement_type)
	if target_cell == Vector2i(-1, -1) or placed_traps.has(target_cell):
		return

	var trap: DefenseTrap = trap_scene.instantiate() as DefenseTrap
	trap.scale = Vector2(_entity_scale, _entity_scale)
	trap.global_position = _grid.sunken_cell_to_world(target_cell)
	trap.setup(target_cell, trap_item)
	trap.trap_broken.connect(_on_trap_broken)
	_world_entities.add_child(trap)

	placed_traps[target_cell] = trap
	_set_carried_item(null)


func _handle_pickup_item(world_pos: Vector2) -> void:
	if carried_item != null:
		return

	var nearby: Dictionary = _find_nearby_pickup(world_pos)
	var pickup_zone: UpgradeZone = nearby["zone"] as UpgradeZone
	var pickup_cell: Vector2i = nearby["cell"]
	if pickup_zone != null and pickup_cell != Vector2i(-1, -1):
		var item_data: UpgradeItemData = pickup_zone.take_pickup(pickup_cell)
		if item_data != null:
			if item_data is UpgradeConsumableData:
				consumable_used.emit(item_data as UpgradeConsumableData)
			else:
				_set_carried_item(item_data)


func _has_staged_pickup_at(cell: Vector2i) -> bool:
	for zone: UpgradeZone in _upgrade_zones:
		if zone != null and zone.has_pickup_at(cell):
			return true
	return false


func _find_nearby_pickup(world_pos: Vector2) -> Dictionary:
	var eff_radius: float = tower_pickup_radius * _entity_scale
	var best_zone: UpgradeZone = null
	var best_cell: Vector2i = Vector2i(-1, -1)
	var best_dist_sq: float = INF
	for zone: UpgradeZone in _upgrade_zones:
		if zone == null:
			continue
		var res: Dictionary = zone.find_nearest_pickup(world_pos, eff_radius)
		var cell: Vector2i = res["cell"]
		var dist_sq: float = res["dist_sq"]
		if cell != Vector2i(-1, -1) and dist_sq < best_dist_sq:
			best_dist_sq = dist_sq
			best_cell = cell
			best_zone = zone
	return { "zone": best_zone, "cell": best_cell }


func _find_target_trap_cell(world_pos: Vector2, placement_type: UpgradeTrapData.PlacementType) -> Vector2i:
	var reach_px: float = float(_grid.cell_size) * trap_placement_reach_cells
	var reach_sq: float = reach_px * reach_px

	if placement_type == UpgradeTrapData.PlacementType.ENTRANCE:
		var best_entry: Vector2i = Vector2i(-1, -1)
		var best_dist_sq: float = reach_sq
		for entry: Vector2i in _grid.entry_cells:
			var dist_sq: float = world_pos.distance_squared_to(_grid.cell_to_world(entry))
			if dist_sq <= best_dist_sq:
				best_dist_sq = dist_sq
				best_entry = entry
		return best_entry

	var player_cell: Vector2i = _grid.world_to_cell(world_pos)
	var face: Vector2 = _player.facing_direction if _player != null else Vector2.DOWN
	var step: Vector2i
	if absf(face.x) >= absf(face.y):
		step = Vector2i(1 if face.x >= 0.0 else -1, 0)
	else:
		step = Vector2i(0, 1 if face.y >= 0.0 else -1)

	var front_cell: Vector2i = player_cell + step
	if _grid.is_path_cell(front_cell) and not _grid.is_entry_cell(front_cell):
		return front_cell

	var best_path: Vector2i = Vector2i(-1, -1)
	var best_path_dist_sq: float = reach_sq
	for dy: int in range(-2, 3):
		for dx: int in range(-2, 3):
			var cand: Vector2i = player_cell + Vector2i(dx, dy)
			if not _grid.is_path_cell(cand) or _grid.is_entry_cell(cand):
				continue
			var dist_sq: float = world_pos.distance_squared_to(_grid.cell_to_world(cand))
			if dist_sq <= best_path_dist_sq:
				best_path_dist_sq = dist_sq
				best_path = cand
	return best_path


func _on_trap_broken(cell: Vector2i) -> void:
	placed_traps.erase(cell)
	if carried_item is UpgradeTrapData:
		_refresh_carried_item_overlay()


func _refresh_carried_item_overlay() -> void:
	if _grid == null:
		return
	if carried_item == null:
		if _placement_overlay != null:
			_placement_overlay.clear_highlights()
		_clear_upgrade_tower_highlights()
		_update_trash_bin_highlight(false)
		return

	var targeting_bin: bool = _player != null and _is_near_trash_bin(_player.global_position)
	_update_trash_bin_highlight(true, targeting_bin)

	if carried_item is TowerData:
		var t_data: TowerData = carried_item as TowerData
		if _placement_overlay != null:
			_placement_overlay.z_index = 0
			_placement_overlay.set_highlighted_cells(_compute_valid_tower_cell_rects(t_data))
		_update_upgrade_tower_highlights(t_data, null)
		return

	_clear_upgrade_tower_highlights()
	if carried_item is UpgradeTrapData:
		var trap_item: UpgradeTrapData = carried_item as UpgradeTrapData
		if _placement_overlay != null:
			_placement_overlay.z_index = -1 if trap_item.placement_type == UpgradeTrapData.PlacementType.ENTRANCE else -2
			_placement_overlay.set_highlighted_cells(_compute_valid_trap_cell_rects(trap_item.placement_type))
		return

	if _placement_overlay != null:
		_placement_overlay.clear_highlights()


func _compute_valid_tower_cell_rects(t_data: TowerData) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	if _grid == null or t_data == null:
		return rects

	var valid_cells: Dictionary = {}
	var fp: Vector2i = t_data.get_footprint_size()
	var max_col: int = _grid.grid_columns - fp.x + 1
	var max_row: int = _grid.grid_rows - fp.y + 1
	for row: int in range(_grid.top_wall_rows, max_row):
		for col: int in range(0, max_col):
			var check: PlacementEval = _classify_tower_origin(Vector2i(col, row), t_data)
			if check.mode == PlacementEval.Mode.PLACE:
				for cell: Vector2i in check.cells:
					valid_cells[cell] = true

	var cell_sz: Vector2 = Vector2(float(_grid.cell_size), float(_grid.cell_size))
	var half_sz: Vector2 = cell_sz * 0.5
	for cell_key: Variant in valid_cells.keys():
		rects.append(Rect2(_grid.cell_to_world(cell_key as Vector2i) - half_sz, cell_sz))
	return rects


func _compute_valid_trap_cell_rects(placement_type: UpgradeTrapData.PlacementType) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	if _grid == null:
		return rects

	var cell_sz: Vector2 = Vector2(float(_grid.cell_size), float(_grid.cell_size))
	var half_sz: Vector2 = cell_sz * 0.5
	if placement_type == UpgradeTrapData.PlacementType.ENTRANCE:
		for entry: Vector2i in _grid.entry_cells:
			if not placed_traps.has(entry):
				rects.append(Rect2(_grid.sunken_cell_to_world(entry) - half_sz, cell_sz))
		return rects

	for row: int in range(_grid.top_wall_rows, _grid.grid_rows):
		for col: int in range(_grid.grid_columns):
			var cell: Vector2i = Vector2i(col, row)
			if _grid.is_path_cell(cell) and not _grid.is_entry_cell(cell) and not placed_traps.has(cell):
				rects.append(Rect2(_grid.sunken_cell_to_world(cell) - half_sz, cell_sz))
	return rects


func _get_unique_placed_towers() -> Array[Tower]:
	var result: Array[Tower] = []
	var seen: Dictionary = {}
	for cell_key: Variant in placed_towers.keys():
		var tower: Tower = placed_towers[cell_key] as Tower
		if tower == null or not is_instance_valid(tower):
			continue
		var t_id: int = tower.get_instance_id()
		if not seen.has(t_id):
			seen[t_id] = true
			result.append(tower)
	return result


func _is_near_trash_bin(world_pos: Vector2) -> bool:
	if _trash_bin == null or not is_instance_valid(_trash_bin):
		return false
	return _trash_bin.is_within_interact_range(world_pos, _entity_scale)


func _update_trash_bin_highlight(active: bool, is_targeted: bool = false) -> void:
	if _trash_bin == null or not is_instance_valid(_trash_bin):
		return
	if active:
		FocusHighlightComponent.set_on_node(_trash_bin, true, BREAK_FOCUS_COLOR if is_targeted else BREAK_ALL_HIGHLIGHT_COLOR)
		_trash_bin.set_delete_overlay_visible(true, is_targeted)
	else:
		FocusHighlightComponent.set_on_node(_trash_bin, false)
		_trash_bin.set_delete_overlay_visible(false)


func _update_upgrade_tower_highlights(t_data: TowerData, targeted_tower: Tower = null) -> void:
	for tower: Tower in _get_unique_placed_towers():
		if t_data != null and tower.can_merge_with(t_data):
			var is_target: bool = (tower == targeted_tower)
			FocusHighlightComponent.set_on_node(tower, true, UPGRADE_FOCUS_COLOR if is_target else UPGRADE_ALL_HIGHLIGHT_COLOR)
			tower.set_upgrade_overlay_visible(true, is_target)
		else:
			FocusHighlightComponent.set_on_node(tower, false)
			tower.set_upgrade_overlay_visible(false)


func _clear_upgrade_tower_highlights() -> void:
	if _player != null and _player.is_break_mode():
		return
	for tower: Tower in _get_unique_placed_towers():
		FocusHighlightComponent.set_on_node(tower, false)
		tower.set_upgrade_overlay_visible(false)


func _update_break_mode_highlights(active: bool, targeted_tower: Tower = null) -> void:
	for tower: Tower in _get_unique_placed_towers():
		if active:
			var is_target: bool = (tower == targeted_tower)
			FocusHighlightComponent.set_on_node(tower, true, BREAK_FOCUS_COLOR if is_target else BREAK_ALL_HIGHLIGHT_COLOR)
			tower.set_break_overlay_visible(true, is_target)
		else:
			FocusHighlightComponent.set_on_node(tower, false)
			tower.set_break_overlay_visible(false)


func _on_player_break_mode_changed(active: bool) -> void:
	if not active:
		_update_break_mode_highlights(false)
	else:
		_set_focused_node(null)
		_update_break_mode_highlights(true, _find_nearby_tower(_player.global_position) if _player != null else null)


func _find_nearby_tower(world_pos: Vector2) -> Tower:
	if _grid == null or placed_towers.is_empty():
		return null
	var eff_radius: float = tower_pickup_radius * _entity_scale
	var best_dist_sq: float = eff_radius * eff_radius
	var best_tower: Tower = null

	for tower: Tower in _get_unique_placed_towers():
		var min_tower_dist_sq: float = INF
		if tower.occupied_cells.is_empty():
			min_tower_dist_sq = world_pos.distance_squared_to(tower.global_position)
		else:
			for occ_cell: Vector2i in tower.occupied_cells:
				var cell_dist_sq: float = world_pos.distance_squared_to(_grid.cell_to_world(occ_cell))
				if cell_dist_sq < min_tower_dist_sq:
					min_tower_dist_sq = cell_dist_sq
		if min_tower_dist_sq <= best_dist_sq:
			best_dist_sq = min_tower_dist_sq
			best_tower = tower
	return best_tower


func _on_player_attack_requested(world_pos: Vector2) -> void:
	if _player == null or carried_item != null:
		return
	var nearby_pickup: Dictionary = _find_nearby_pickup(world_pos)
	if nearby_pickup["zone"] != null and nearby_pickup["cell"] != Vector2i(-1, -1):
		_handle_pickup_item(world_pos)
		return
	_player.perform_hammer_swing(true)


func _on_player_break_requested(world_pos: Vector2) -> void:
	if _player == null or carried_item != null:
		return
	var nearby_pickup: Dictionary = _find_nearby_pickup(world_pos)
	if nearby_pickup["zone"] != null and nearby_pickup["cell"] != Vector2i(-1, -1):
		_handle_pickup_item(world_pos)
		return
	_player.enter_break_mode()


func _on_player_break_action_requested(world_pos: Vector2, from_attack_key: bool) -> void:
	if _player == null:
		return
	var target_tower: Tower = _find_nearby_tower(world_pos)
	if target_tower != null and is_instance_valid(target_tower):
		if _player.perform_hammer_swing(false, target_tower.global_position):
			_player.exit_break_mode()
			target_tower.break_tower()
		return

	_player.exit_break_mode()
	var nearby_pickup: Dictionary = _find_nearby_pickup(world_pos)
	if nearby_pickup["zone"] != null and nearby_pickup["cell"] != Vector2i(-1, -1):
		_handle_pickup_item(world_pos)
		return

	if from_attack_key:
		_player.perform_hammer_swing(true)


func _on_tower_broken(tower: Tower) -> void:
	if tower == null:
		return
	var cells_to_clear: Array[Vector2i] = tower.occupied_cells.duplicate()
	if cells_to_clear.is_empty() and tower.grid_cell != Vector2i(-1, -1):
		cells_to_clear.append(tower.grid_cell)
	for cell: Vector2i in cells_to_clear:
		if placed_towers.get(cell) == tower:
			placed_towers.erase(cell)

	if _focused_node == tower:
		_set_focused_node(null)

	_apply_tower_break_reward(tower)


func _apply_tower_break_reward(tower: Tower) -> void:
	if _grid == null or tower == null:
		return
	var info: Dictionary = tower.get_break_reward_info()
	var heal_amt: int = int(info["heal"])
	var max_amt: int = int(info["max_hp"])
	if heal_amt <= 0 and max_amt <= 0:
		return
	var exit_door: ExitDoor = _grid.get_exit_door()
	if exit_door == null:
		return
	if max_amt > 0:
		exit_door.increase_max_health(max_amt, heal_amt)
	elif heal_amt > 0:
		exit_door.heal_door(heal_amt)


func _on_tower_projectile_fired(
	projectile_scene: PackedScene,
	attack_data: AttackData,
	muzzle_pos: Vector2,
	direction: Vector2
) -> void:
	projectile_fired.emit(projectile_scene, attack_data, muzzle_pos, direction)
