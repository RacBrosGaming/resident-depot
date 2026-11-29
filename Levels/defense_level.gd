@tool
class_name DefenseLevel
extends Node2D
## Independently runnable left-side tower defense area.
## Coordinates DefenseGrid (dynamic 3-entry path + raised buildable platforms), Path2D lanes,
## Zombie spawning, puzzle-delivered upgrade boxes in the bottom 2 staging rows,
## single-item player carry, additive turret upgrades, path traps, barricades, and player consumables.

## Emitted when a zombie reaches the bottom-center exit.
signal zombie_escaped()
## Emitted when the player places a new turret on a buildable cell.
signal turret_placed(cell: Vector2i, turret: Turret)
## Emitted when the player picks up a placed turret into their single-item inventory.
signal turret_picked_up(cell: Vector2i, turret_data: TurretData)
## Emitted when an upgrade item (modifier or turret swap) is equipped onto a placed turret.
signal turret_upgraded(cell: Vector2i, turret: Turret, upgrade: UpgradeItemData)
## Emitted when a spike trap or entrance barricade is placed on the grid.
signal trap_placed(cell: Vector2i, trap: DefenseTrap)
## Emitted when a delivered upgrade box is spawned in the bottom staging area.
signal upgrade_delivered_spawned(cell: Vector2i, item: UpgradeItemData)
## Emitted whenever the player's single carried item slot changes (item or null when empty).
signal carried_item_changed(item: UpgradeItemData)

## Scene instantiated when spawning zombies along the Path2D lanes.
@export var zombie_scene: PackedScene = preload("res://Entities/Zombie/zombie.tscn")
## Scene instantiated when placing defense turrets.
@export var turret_scene: PackedScene = preload("res://Entities/Defense/turret.tscn")
## Scene instantiated for delivered upgrade boxes in the bottom 2 staging rows.
@export var delivery_pickup_scene: PackedScene = preload("res://Entities/upgrade_pickup.tscn")
## Scene instantiated for sunken-path spike traps and entrance barricades.
@export var trap_scene: PackedScene = preload("res://Entities/Defense/defense_trap.tscn")
## Pool of deliverable upgrade items rolled whenever the puzzle side delivers upgrades.
@export var upgrade_pool: Array[UpgradeItemData] = [
	preload("res://Resources/Turrets/turret_default.tres"),
	preload("res://Resources/Upgrades/Modifiers/upgrade_faster_bullets.tres"),
	preload("res://Resources/Upgrades/Modifiers/upgrade_more_bullets.tres"),
	preload("res://Resources/Upgrades/Modifiers/upgrade_aoe_splash.tres"),
	preload("res://Resources/Upgrades/Traps/upgrade_spike_trap.tres"),
	preload("res://Resources/Upgrades/Traps/upgrade_barricade.tres"),
	preload("res://Resources/Upgrades/Player/upgrade_health_recovery.tres"),
	preload("res://Resources/Upgrades/Player/upgrade_health_increase.tres"),
	preload("res://Resources/Upgrades/Player/upgrade_speed_boost.tres"),
]
## Maximum distance in pixels from the player to pick up a delivery box or interact with a nearby turret.
@export_range(12.0, 96.0, 2.0) var turret_pickup_radius: float = 28.0
## Maximum reach in grid cells for placing spike traps onto adjacent path cells or barricades onto entrances.
@export_range(1.0, 3.0, 0.1) var trap_placement_reach_cells: float = 1.65
## Automatically spawn zombies periodically so the defense lane is active immediately.
@export var auto_spawn_enabled: bool = true
## Delay in seconds between spawned zombies.
@export_range(0.25, 15.0, 0.25) var spawn_interval: float = 2.5
## Scales player, zombies, turrets, traps, pickups, and projectiles to match GridConfig.
@export var scale_entities_to_cell_size: bool = true

@export_group("Debug Visualization")
## Draws all three Path2D curves on top of the grid inside the Godot editor.
@export var debug_draw_paths_in_editor: bool = true:
	set(value):
		debug_draw_paths_in_editor = value
		_update_debug_overlay()
## Draws all three Path2D curves on top of the grid while the game is running.
@export var debug_draw_paths_at_runtime: bool = false:
	set(value):
		debug_draw_paths_at_runtime = value
		_update_debug_overlay()

const DEBUG_LANE_COLORS: Array[Color] = [
	Color(0.25, 0.85, 1.0, 0.9), # TopLeftPath (cyan)
	Color(0.35, 1.0, 0.45, 0.9), # TopPath (green)
	Color(1.0, 0.72, 0.25, 0.9), # TopRightPath (amber)
]
const DEBUG_LANE_OFFSETS: Array[Vector2] = [
	Vector2(-3.0, -2.0),
	Vector2(0.0, 0.0),
	Vector2(3.0, 2.0),
]

const PREVIEW_VALID_MODULATE: Color = Color(0.78, 1.0, 0.88, 0.5)
const PREVIEW_SWAP_MODULATE: Color = Color(0.55, 0.9, 1.0, 0.65)
const PREVIEW_BLOCKED_MODULATE: Color = Color(1.0, 0.35, 0.35, 0.45)

@onready var defense_grid: DefenseGrid = $DefenseGrid
@onready var world_entities: Node2D = $WorldEntities
@onready var top_left_path: Path2D = $WorldEntities/Paths/TopLeftPath
@onready var top_path: Path2D = $WorldEntities/Paths/TopPath
@onready var top_right_path: Path2D = $WorldEntities/Paths/TopRightPath
@onready var platform_entities: Node2D = $PlatformEntities
@onready var defense_player: DefensePlayer = $PlatformEntities/DefensePlayer
@onready var left_upgrade_zone: UpgradeZone = $PlatformEntities/LeftUpgradeZone
@onready var right_upgrade_zone: UpgradeZone = $PlatformEntities/RightUpgradeZone
@onready var turrets_container: Node2D = $PlatformEntities/Turrets
@onready var projectiles_container: Node2D = $Projectiles
@onready var spawn_timer: Timer = $SpawnTimer

## Single-item inventory slot currently carried by the defense player (null when hands are empty).
var carried_item: UpgradeItemData = null

var _entry_paths: Array[Path2D] = []
var _upgrade_zones: Array[UpgradeZone] = []
var _placed_turrets: Dictionary = {}
var _placed_traps: Dictionary = {}
var _next_spawn_index: int = 0
var _debug_overlay: Node2D = null
var _placement_preview: Turret = null
var _preview_turret_data: TurretData = null
var _trap_preview: DefenseTrap = null
var _preview_trap_item: UpgradeItemData = null
var _focused_node: Node = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


class _PathDebugOverlay extends Node2D:
	var level: DefenseLevel

	func _draw() -> void:
		if level != null:
			level.draw_debug_paths_on_canvas(self)


func _ready() -> void:
	_entry_paths = [top_left_path, top_path, top_right_path]
	_upgrade_zones = []
	for zone: UpgradeZone in [left_upgrade_zone, right_upgrade_zone]:
		if zone != null:
			_upgrade_zones.append(zone)
			if not zone.upgrade_spawned.is_connected(_on_zone_upgrade_spawned):
				zone.upgrade_spawned.connect(_on_zone_upgrade_spawned)
	if not defense_grid.grid_regenerated.is_connected(_sync_paths_from_grid):
		defense_grid.grid_regenerated.connect(_sync_paths_from_grid)

	_ensure_debug_overlay()
	_sync_paths_from_grid()

	if Engine.is_editor_hint():
		return

	_rng.randomize()
	_create_placement_previews()
	_register_preplaced_pickups()
	_spawn_zone_starting_upgrades()
	_set_carried_item(null)
	defense_player.interact_requested.connect(_on_player_interact_requested)
	if not GameEvents.upgrades_delivered.is_connected(_on_upgrades_delivered):
		GameEvents.upgrades_delivered.connect(_on_upgrades_delivered)

	spawn_timer.wait_time = spawn_interval
	spawn_timer.timeout.connect(_on_spawn_timer_timeout)
	if auto_spawn_enabled:
		spawn_zombie(0)
		spawn_timer.start()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_update_placement_previews()


## Returns the uniform entity scale multiplier directly from GridConfig.
func get_entity_scale_factor() -> float:
	if not scale_entities_to_cell_size:
		return 1.0
	return GridConfig.get_shared().get_entity_scale_factor()


## Returns true if the player is currently holding an item in their single-slot inventory.
func has_carried_item() -> bool:
	return carried_item != null


## Places an upgrade item into the player's single-slot inventory if empty. Returns true on success.
func try_give_item(item: UpgradeItemData) -> bool:
	if item == null or carried_item != null:
		return false
	_set_carried_item(item)
	return true


## Clears the player's single-slot inventory.
func clear_carried_item() -> void:
	if carried_item == null:
		return
	_set_carried_item(null)


## Splits delivered UpgradeItemData into Left (TurretData + UpgradeTrapData) and Right
## (UpgradeModifierData + UpgradePlayerData) upgrade zones. When a zone is full, it evicts
## its oldest upgrade rather than overflowing. Returns the number of boxes spawned.
func deliver_upgrade_items(items: Array[UpgradeItemData]) -> int:
	if items.is_empty():
		return 0

	var left_items: Array[UpgradeItemData] = []
	var right_items: Array[UpgradeItemData] = []
	for item: UpgradeItemData in items:
		if item == null:
			continue
		if _is_left_zone_item(item):
			left_items.append(item)
		else:
			right_items.append(item)

	var spawned: int = 0
	if left_upgrade_zone != null and not left_items.is_empty():
		spawned += left_upgrade_zone.spawn_items(left_items, _placed_turrets)
	if right_upgrade_zone != null and not right_items.is_empty():
		spawned += right_upgrade_zone.spawn_items(right_items, _placed_turrets)
	return spawned


## Spawns `count` random eligible upgrade boxes from `upgrade_pool` into unoccupied staging cells
## in the bottom 2 walkable rows near the door (useful for standalone testing).
func deliver_upgrades(count: int, max_tier: int = 5) -> int:
	if count <= 0 or upgrade_pool.is_empty():
		return 0

	var rolled: Array[UpgradeItemData] = []
	for _i: int in range(count):
		var template: UpgradeItemData = _pick_random_upgrade_template(max_tier)
		if template != null:
			rolled.append(template)
	return deliver_upgrade_items(rolled)


## Spawns a zombie on the given entry lane (0 = top-left, 1 = top, 2 = top-right; -1 = cycle).
func spawn_zombie(entry_index: int = -1) -> Zombie:
	if zombie_scene == null or _entry_paths.is_empty():
		return null

	var lane_idx: int = entry_index
	if lane_idx < 0 or lane_idx >= _entry_paths.size():
		lane_idx = _next_spawn_index % _entry_paths.size()
		_next_spawn_index += 1

	defense_grid.open_entry_door(lane_idx)

	var target_path: Path2D = _entry_paths[lane_idx]
	if target_path.curve == null or target_path.curve.get_baked_length() <= 0.0:
		return null

	var scale_factor: float = get_entity_scale_factor()
	var zombie: Zombie = zombie_scene.instantiate() as Zombie
	zombie.scale = Vector2(scale_factor, scale_factor)
	zombie.reached_exit.connect(_on_zombie_reached_exit)
	target_path.add_child(zombie)
	return zombie


## Draws color-coded debug polylines and waypoints for all three Path2D curves.
func draw_debug_paths_on_canvas(canvas: CanvasItem) -> void:
	var should_draw: bool = debug_draw_paths_in_editor if Engine.is_editor_hint() else debug_draw_paths_at_runtime
	if not should_draw:
		return

	for i: int in range(_entry_paths.size()):
		var path_node: Path2D = _entry_paths[i]
		if path_node == null or path_node.curve == null or path_node.curve.point_count < 2:
			continue

		var color: Color = DEBUG_LANE_COLORS[i % DEBUG_LANE_COLORS.size()]
		var offset: Vector2 = DEBUG_LANE_OFFSETS[i % DEBUG_LANE_OFFSETS.size()]
		var raw_points: PackedVector2Array = path_node.curve.get_baked_points()
		if raw_points.size() < 2:
			continue

		var shifted: PackedVector2Array = PackedVector2Array()
		shifted.resize(raw_points.size())
		for p_idx: int in range(raw_points.size()):
			shifted[p_idx] = raw_points[p_idx] + offset
		canvas.draw_polyline(shifted, color, 2.0, true)

		for pt_idx: int in range(path_node.curve.point_count):
			var pt: Vector2 = path_node.curve.get_point_position(pt_idx) + offset
			canvas.draw_circle(pt, 3.0, color)


func _set_carried_item(item: UpgradeItemData) -> void:
	carried_item = item
	if defense_player != null:
		defense_player.set_carried_item_display(carried_item)
	carried_item_changed.emit(carried_item)


func _pick_random_upgrade_template(max_tier: int = 5) -> UpgradeItemData:
	var eligible: Array[UpgradeItemData] = []
	var fallback: Array[UpgradeItemData] = []
	for entry: UpgradeItemData in upgrade_pool:
		if entry == null:
			continue
		fallback.append(entry)
		if entry.tier <= max_tier:
			eligible.append(entry)
	var pool: Array[UpgradeItemData] = eligible if not eligible.is_empty() else fallback
	if pool.is_empty():
		return null
	return pool[_rng.randi_range(0, pool.size() - 1)]


func _ensure_debug_overlay() -> void:
	if _debug_overlay != null and is_instance_valid(_debug_overlay):
		return
	var overlay: _PathDebugOverlay = _PathDebugOverlay.new()
	overlay.name = "PathDebugOverlay"
	overlay.z_index = 10
	overlay.level = self
	add_child(overlay)
	_debug_overlay = overlay


func _update_debug_overlay() -> void:
	if _debug_overlay != null and is_instance_valid(_debug_overlay):
		_debug_overlay.queue_redraw()


func _sync_paths_from_grid() -> void:
	for i: int in range(_entry_paths.size()):
		if i < defense_grid.get_entry_count():
			_entry_paths[i].curve = defense_grid.build_curve_for_entry(i)
	var scale_factor: float = get_entity_scale_factor()
	_sync_upgrade_zones(scale_factor)
	if defense_player != null:
		defense_player.scale = Vector2(scale_factor, scale_factor)
		var spawn_cell: Vector2i = defense_grid.get_default_player_spawn_cell()
		if Engine.is_editor_hint():
			defense_player.global_position = defense_grid.cell_to_world(spawn_cell)
		else:
			defense_player.configure_grid(defense_grid)
			defense_player.set_grid_cell(spawn_cell)
	_update_debug_overlay()


func _sync_upgrade_zones(scale_factor: float) -> void:
	var staging_cells: Array[Vector2i] = []
	for zone: UpgradeZone in _upgrade_zones:
		if zone == null:
			continue
		if delivery_pickup_scene != null:
			zone.pickup_scene = delivery_pickup_scene
		zone.configure(defense_grid, scale_factor)
		staging_cells.append_array(zone.get_zone_cells())
	if not _upgrade_zones.is_empty():
		defense_grid.set_staging_cells(staging_cells)


func _is_left_zone_item(item: UpgradeItemData) -> bool:
	return item is TurretData or item is UpgradeTrapData


func _on_zone_upgrade_spawned(cell: Vector2i, item: UpgradeItemData) -> void:
	upgrade_delivered_spawned.emit(cell, item)


func _on_spawn_timer_timeout() -> void:
	spawn_zombie(-1)


func _on_zombie_reached_exit(_zombie: Zombie) -> void:
	if Engine.is_editor_hint():
		return
	zombie_escaped.emit()
	GameEvents.zombie_escaped.emit()


func _on_upgrades_delivered(items: Array[UpgradeItemData]) -> void:
	if Engine.is_editor_hint():
		return
	deliver_upgrade_items(items)


func _spawn_zone_starting_upgrades() -> void:
	for zone: UpgradeZone in _upgrade_zones:
		if zone != null:
			zone.spawn_starting_upgrades(_placed_turrets)


func _register_preplaced_pickups() -> void:
	if defense_grid == null:
		return
	for zone: UpgradeZone in _upgrade_zones:
		if zone != null:
			zone.register_preplaced_pickups()

	# Also capture any loose UpgradePickup nodes placed outside a zone in the editor.
	var loose_pickups: Array[UpgradePickup] = []
	_collect_loose_pickups(self, loose_pickups)
	for pickup: UpgradePickup in loose_pickups:
		var target_zone: UpgradeZone = _resolve_zone_for_pickup(pickup)
		if target_zone != null:
			target_zone.register_pickup(pickup)


func _collect_loose_pickups(node: Node, out_pickups: Array[UpgradePickup]) -> void:
	for child: Node in node.get_children():
		if child is UpgradeZone:
			continue
		if child is UpgradePickup:
			out_pickups.append(child as UpgradePickup)
		else:
			_collect_loose_pickups(child, out_pickups)


func _resolve_zone_for_pickup(pickup: UpgradePickup) -> UpgradeZone:
	var cell: Vector2i = defense_grid.world_to_cell(pickup.global_position)
	for zone: UpgradeZone in _upgrade_zones:
		if zone != null and zone.has_cell(cell):
			return zone
	if pickup.upgrade_data != null and _is_left_zone_item(pickup.upgrade_data):
		return left_upgrade_zone
	return right_upgrade_zone if right_upgrade_zone != null else left_upgrade_zone


func _has_staged_pickup_at(cell: Vector2i) -> bool:
	for zone: UpgradeZone in _upgrade_zones:
		if zone != null and zone.has_pickup_at(cell):
			return true
	return false


func _find_nearby_pickup(world_pos: Vector2) -> Dictionary:
	var eff_radius: float = turret_pickup_radius * get_entity_scale_factor()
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


func _create_placement_previews() -> void:
	var scale_factor: float = get_entity_scale_factor()
	if turret_scene != null and turrets_container != null:
		var preview: Turret = turret_scene.instantiate() as Turret
		preview.name = "TurretPlacementPreview"
		preview.scale = Vector2(scale_factor, scale_factor)
		preview.set_preview_mode(true)
		preview.set_platform_elevation(0.0)
		preview.visible = false
		turrets_container.add_child(preview)
		_placement_preview = preview

	if trap_scene != null and world_entities != null:
		var trap_prev: DefenseTrap = trap_scene.instantiate() as DefenseTrap
		trap_prev.name = "TrapPlacementPreview"
		trap_prev.scale = Vector2(scale_factor, scale_factor)
		trap_prev.set_preview_mode(true)
		trap_prev.visible = false
		world_entities.add_child(trap_prev)
		_trap_preview = trap_prev


func _set_focused_node(node: Node, focus_color: Color = Color.WHITE) -> void:
	if _focused_node != null and _focused_node != node and is_instance_valid(_focused_node):
		FocusHighlightComponent.set_on_node(_focused_node, false)
	_focused_node = node
	if _focused_node != null and is_instance_valid(_focused_node):
		FocusHighlightComponent.set_on_node(_focused_node, true, focus_color)


func _update_placement_previews() -> void:
	if defense_player == null or defense_grid == null:
		return

	if defense_player.is_jumping():
		if _placement_preview != null:
			_placement_preview.visible = false
		if _trap_preview != null:
			_trap_preview.visible = false
		_set_focused_node(null)
		return

	if carried_item == null:
		if _placement_preview != null:
			_placement_preview.visible = false
		if _trap_preview != null:
			_trap_preview.visible = false
		var nearby: Dictionary = _find_nearby_pickup(defense_player.global_position)
		var pickup_zone: UpgradeZone = nearby["zone"] as UpgradeZone
		var pickup_cell: Vector2i = nearby["cell"]
		var pickup: UpgradePickup = pickup_zone.get_pickup_at(pickup_cell) if pickup_zone != null else null
		if pickup != null and is_instance_valid(pickup):
			var focus_color: Color = pickup.upgrade_data.accent_color if pickup.upgrade_data != null else Color.WHITE
			_set_focused_node(pickup, focus_color)
		else:
			_set_focused_node(null)
		return

	var scale_factor: float = get_entity_scale_factor()

	# Turret placement / turret-swap preview.
	if carried_item is TurretData and _placement_preview != null:
		var t_data: TurretData = carried_item as TurretData
		if _trap_preview != null:
			_trap_preview.visible = false
		var eval: Dictionary = _evaluate_turret_placement(defense_player.global_position, t_data)
		var mode: String = eval["mode"]
		if mode == "hidden":
			_placement_preview.visible = false
			_set_focused_node(null)
			return
		if t_data != null and t_data != _preview_turret_data:
			_preview_turret_data = t_data
			_placement_preview.apply_turret_data(t_data)
		_placement_preview.scale = Vector2(scale_factor, scale_factor)
		_placement_preview.set_platform_elevation(0.0)
		_placement_preview.global_position = eval["world_pos"]
		if mode == "swap":
			_placement_preview.modulate = PREVIEW_SWAP_MODULATE
			_set_focused_node(eval["existing"] as Turret, t_data.accent_color)
		elif mode == "place":
			_placement_preview.modulate = PREVIEW_VALID_MODULATE
			_set_focused_node(null)
		else:
			_placement_preview.modulate = PREVIEW_BLOCKED_MODULATE
			_set_focused_node(null)
		_placement_preview.visible = true
		return

	if _placement_preview != null:
		_placement_preview.visible = false

	# Turret modifier focus highlight on the nearest placed turret in range.
	if carried_item is UpgradeModifierData:
		if _trap_preview != null:
			_trap_preview.visible = false
		var focus_cell: Vector2i = _find_nearby_cell_in_dict(defense_player.global_position, _placed_turrets)
		var focus_turret: Turret = _placed_turrets.get(focus_cell, null) as Turret
		_set_focused_node(focus_turret, carried_item.accent_color)
		return

	_set_focused_node(null)

	# Spike trap / entrance barricade preview.
	if carried_item is UpgradeTrapData and _trap_preview != null:
		var trap_item: UpgradeTrapData = carried_item as UpgradeTrapData
		var target_cell: Vector2i = _find_target_trap_cell(defense_player.global_position, trap_item.placement_type)
		if target_cell == Vector2i(-1, -1):
			_trap_preview.visible = false
			return
		if trap_item != _preview_trap_item:
			_preview_trap_item = trap_item
			_trap_preview.setup(target_cell, trap_item)
		_trap_preview.scale = Vector2(scale_factor, scale_factor)
		_trap_preview.global_position = defense_grid.sunken_cell_to_world(target_cell)
		_trap_preview.modulate = PREVIEW_BLOCKED_MODULATE if _placed_traps.has(target_cell) else PREVIEW_VALID_MODULATE
		_trap_preview.visible = true
		return

	if _trap_preview != null:
		_trap_preview.visible = false


func _on_player_interact_requested(world_pos: Vector2) -> void:
	if has_carried_item():
		_handle_use_carried_item(world_pos)
	else:
		_handle_pickup_item(world_pos)


func _handle_use_carried_item(world_pos: Vector2) -> void:
	if carried_item == null:
		return

	if carried_item is TurretData:
		_handle_place_or_swap_turret(world_pos, carried_item as TurretData)
	elif carried_item is UpgradeModifierData:
		_handle_equip_turret_modifier(world_pos, carried_item as UpgradeModifierData)
	elif carried_item is UpgradeTrapData:
		_handle_place_trap(world_pos, carried_item as UpgradeTrapData)
	elif carried_item is UpgradePlayerData:
		if defense_player.apply_consumable_upgrade(carried_item as UpgradePlayerData):
			_set_carried_item(null)


func _handle_place_or_swap_turret(world_pos: Vector2, t_data: TurretData) -> void:
	if turret_scene == null or t_data == null:
		return

	var eval: Dictionary = _evaluate_turret_placement(world_pos, t_data)
	var mode: String = eval["mode"]
	if mode != "place" and mode != "swap":
		return

	var origin: Vector2i = eval["origin"]
	var fp_cells: Array[Vector2i] = eval["cells"]
	var target_world_pos: Vector2 = eval["world_pos"]

	# Placing a turret upgrade onto an existing turret swaps its visuals & projectile sprite
	# (and expands 1x1 -> 2x2 when the surrounding cells are free) while preserving stacked modifiers.
	if mode == "swap":
		var existing: Turret = eval["existing"] as Turret
		if existing != null and is_instance_valid(existing):
			if existing.apply_upgrade(t_data):
				_unregister_turret_cells(existing)
				existing.grid_cell = origin
				existing.global_position = target_world_pos
				_register_turret_cells(existing, fp_cells)
				_set_carried_item(null)
				turret_upgraded.emit(origin, existing, t_data)
		return

	var scale_factor: float = get_entity_scale_factor()
	var turret: Turret = turret_scene.instantiate() as Turret
	turret.grid_cell = origin
	turret.scale = Vector2(scale_factor, scale_factor)
	turret.global_position = target_world_pos
	turret.set_platform_elevation(0.0)
	turret.turret_data = t_data
	turret.projectile_fired.connect(_on_turret_projectile_fired)
	turrets_container.add_child(turret)

	_register_turret_cells(turret, fp_cells)
	_set_carried_item(null)
	turret_placed.emit(origin, turret)


func _evaluate_turret_placement(world_pos: Vector2, t_data: TurretData) -> Dictionary:
	if defense_grid == null or t_data == null:
		return { "mode": "hidden" }

	var anchor_cell: Vector2i = defense_grid.world_to_cell(world_pos)
	if not defense_grid.is_buildable_cell(anchor_cell):
		return { "mode": "hidden" }

	var fp: Vector2i = t_data.get_footprint_size()
	var best_origin: Vector2i = defense_grid.find_best_footprint_origin(
		world_pos,
		fp,
		func(cand: Vector2i) -> bool:
			var check: Dictionary = _classify_turret_origin(cand, fp)
			return check["mode"] == "place" or check["mode"] == "swap"
	)
	return _classify_turret_origin(best_origin, fp)


func _classify_turret_origin(origin: Vector2i, fp: Vector2i) -> Dictionary:
	var fp_cells: Array[Vector2i] = defense_grid.get_footprint_cells(origin, fp)
	var world_center: Vector2 = defense_grid.footprint_to_world(origin, fp)

	var overlapping: Array[Turret] = []
	var all_turret_buildable: bool = true
	for cell: Vector2i in fp_cells:
		if not defense_grid.is_turret_buildable_cell(cell) or _has_staged_pickup_at(cell):
			all_turret_buildable = false
		if _placed_turrets.has(cell):
			var t: Turret = _placed_turrets[cell] as Turret
			if t != null and is_instance_valid(t) and not overlapping.has(t):
				overlapping.append(t)

	if overlapping.is_empty():
		return {
			"mode": "place" if all_turret_buildable else "blocked",
			"origin": origin,
			"cells": fp_cells,
			"world_pos": world_center,
			"existing": null,
		}

	if overlapping.size() == 1 and all_turret_buildable:
		var existing: Turret = overlapping[0]
		var existing_cells: Array[Vector2i] = existing.occupied_cells
		if existing_cells.is_empty():
			existing_cells = [existing.grid_cell]
		var fully_contained: bool = true
		for ec: Vector2i in existing_cells:
			if not fp_cells.has(ec):
				fully_contained = false
				break
		if fully_contained:
			return {
				"mode": "swap",
				"origin": origin,
				"cells": fp_cells,
				"world_pos": world_center,
				"existing": existing,
			}

	return {
		"mode": "blocked",
		"origin": origin,
		"cells": fp_cells,
		"world_pos": world_center,
		"existing": null,
	}


func _register_turret_cells(turret: Turret, cells: Array[Vector2i]) -> void:
	turret.occupied_cells = cells.duplicate()
	for cell: Vector2i in cells:
		_placed_turrets[cell] = turret


func _unregister_turret_cells(turret: Turret) -> void:
	if turret == null:
		return
	var cells: Array[Vector2i] = turret.occupied_cells
	if cells.is_empty():
		cells = [turret.grid_cell]
	for cell: Vector2i in cells:
		if _placed_turrets.get(cell, null) == turret:
			_placed_turrets.erase(cell)
	turret.occupied_cells.clear()


func _handle_equip_turret_modifier(world_pos: Vector2, mod_item: UpgradeModifierData) -> void:
	var target_cell: Vector2i = _find_nearby_cell_in_dict(world_pos, _placed_turrets)
	if target_cell == Vector2i(-1, -1):
		return

	var turret: Turret = _placed_turrets[target_cell] as Turret
	if turret == null or not is_instance_valid(turret):
		return

	if turret.apply_upgrade(mod_item):
		_set_carried_item(null)
		turret_upgraded.emit(target_cell, turret, mod_item)


func _handle_place_trap(world_pos: Vector2, trap_item: UpgradeTrapData) -> void:
	if trap_scene == null or trap_item == null:
		return

	var target_cell: Vector2i = _find_target_trap_cell(world_pos, trap_item.placement_type)
	if target_cell == Vector2i(-1, -1) or _placed_traps.has(target_cell):
		return

	var scale_factor: float = get_entity_scale_factor()
	var trap: DefenseTrap = trap_scene.instantiate() as DefenseTrap
	trap.scale = Vector2(scale_factor, scale_factor)
	trap.global_position = defense_grid.sunken_cell_to_world(target_cell)
	trap.setup(target_cell, trap_item)
	trap.trap_broken.connect(_on_trap_broken)
	world_entities.add_child(trap)

	_placed_traps[target_cell] = trap
	_set_carried_item(null)
	trap_placed.emit(target_cell, trap)


func _handle_pickup_item(world_pos: Vector2) -> void:
	if has_carried_item():
		return

	# Priority 1: Pick up a delivered upgrade box from either upgrade zone.
	var nearby: Dictionary = _find_nearby_pickup(world_pos)
	var pickup_zone: UpgradeZone = nearby["zone"] as UpgradeZone
	var pickup_cell: Vector2i = nearby["cell"]
	if pickup_zone != null and pickup_cell != Vector2i(-1, -1):
		var item_data: UpgradeItemData = pickup_zone.take_pickup(pickup_cell)
		if item_data != null:
			if item_data is UpgradePlayerData:
				defense_player.apply_consumable_upgrade(item_data as UpgradePlayerData)
			else:
				_set_carried_item(item_data)
		return

	# Priority 2: Pick up a placed turret to reposition it.
	var turret_cell: Vector2i = _find_nearby_cell_in_dict(world_pos, _placed_turrets)
	if turret_cell == Vector2i(-1, -1):
		return

	var turret: Turret = _placed_turrets[turret_cell] as Turret
	var anchor_cell: Vector2i = turret.grid_cell if turret != null and is_instance_valid(turret) else turret_cell
	_unregister_turret_cells(turret)
	if _placed_turrets.get(turret_cell, null) == turret:
		_placed_turrets.erase(turret_cell)
	if turret != null and is_instance_valid(turret):
		var saved_data: TurretData = turret.turret_data
		turret.queue_free()
		if saved_data != null:
			_set_carried_item(saved_data)
		turret_picked_up.emit(anchor_cell, saved_data)


func _find_nearby_cell_in_dict(world_pos: Vector2, dict: Dictionary) -> Vector2i:
	if dict.is_empty():
		return Vector2i(-1, -1)

	var direct_cell: Vector2i = defense_grid.world_to_cell(world_pos)
	if dict.has(direct_cell):
		return direct_cell

	var eff_radius: float = turret_pickup_radius * get_entity_scale_factor()
	var best_dist_sq: float = eff_radius * eff_radius
	var found_cell: Vector2i = Vector2i(-1, -1)
	for cell_variant: Variant in dict.keys():
		var cell: Vector2i = cell_variant
		var dist_sq: float = world_pos.distance_squared_to(defense_grid.cell_to_world(cell))
		if dist_sq <= best_dist_sq:
			best_dist_sq = dist_sq
			found_cell = cell
	return found_cell


func _find_target_trap_cell(world_pos: Vector2, placement_type: UpgradeTrapData.PlacementType) -> Vector2i:
	var reach_px: float = float(defense_grid.cell_size) * trap_placement_reach_cells
	var reach_sq: float = reach_px * reach_px

	if placement_type == UpgradeTrapData.PlacementType.ENTRANCE:
		var best_entry: Vector2i = Vector2i(-1, -1)
		var best_dist_sq: float = reach_sq
		for entry: Vector2i in defense_grid.entry_cells:
			var dist_sq: float = world_pos.distance_squared_to(defense_grid.cell_to_world(entry))
			if dist_sq <= best_dist_sq:
				best_dist_sq = dist_sq
				best_entry = entry
		return best_entry

	# PATH_TRAP: prefer the sunken path cell directly in front of the player's facing direction.
	var player_cell: Vector2i = defense_grid.world_to_cell(world_pos)
	var face: Vector2 = defense_player.facing_direction if defense_player != null else Vector2.DOWN
	var step: Vector2i = Vector2i.ZERO
	if absf(face.x) >= absf(face.y):
		step = Vector2i(1 if face.x >= 0.0 else -1, 0)
	else:
		step = Vector2i(0, 1 if face.y >= 0.0 else -1)

	var front_cell: Vector2i = player_cell + step
	if defense_grid.is_path_cell(front_cell) and not defense_grid.is_entry_cell(front_cell):
		return front_cell

	# Fallback: nearest sunken path cell within reach.
	var best_path: Vector2i = Vector2i(-1, -1)
	var best_path_dist_sq: float = reach_sq
	for dy: int in range(-2, 3):
		for dx: int in range(-2, 3):
			var cand: Vector2i = player_cell + Vector2i(dx, dy)
			if not defense_grid.is_path_cell(cand) or defense_grid.is_entry_cell(cand):
				continue
			var dist_sq: float = world_pos.distance_squared_to(defense_grid.cell_to_world(cand))
			if dist_sq <= best_path_dist_sq:
				best_path_dist_sq = dist_sq
				best_path = cand
	return best_path


func _on_trap_broken(cell: Vector2i) -> void:
	_placed_traps.erase(cell)


func _on_turret_projectile_fired(
	projectile_scene: PackedScene,
	projectile_data: ProjectileData,
	muzzle_pos: Vector2,
	direction: Vector2
) -> void:
	if projectile_scene == null or projectiles_container == null:
		return

	var scale_factor: float = get_entity_scale_factor()
	var projectile: TurretProjectile = projectile_scene.instantiate() as TurretProjectile
	projectile.scale = Vector2(scale_factor, scale_factor)
	projectiles_container.add_child(projectile)
	projectile.setup(projectile_data, direction, muzzle_pos)
