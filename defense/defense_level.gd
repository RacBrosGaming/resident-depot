@tool
class_name DefenseLevel
extends Node2D
## Independently runnable left-side tower defense area.
## Coordinates DefenseGrid, Path2D lanes, ZombieWaveManager, UpgradeZones,
## DefensePlacementController, and cross-mode GameEvents delivery/escape signals.

## Scene instantiated when spawning zombies along the Path2D lanes.
@export var zombie_scene: PackedScene = preload("res://defense/defense_zombie.tscn")
## Scene instantiated for delivered upgrade boxes in the bottom 2 staging rows.
@export var delivery_pickup_scene: PackedScene = preload("res://shared/upgrade_pickup.tscn")
## Automatically start zombie waves when the defense level loads.
@export var auto_spawn_enabled: bool = true

@export_group("Debug Visualization")
## Draws all three Path2D curves on top of the grid inside the Godot editor.
@export var debug_draw_paths_in_editor: bool = true:
	set(value):
		debug_draw_paths_in_editor = value
		queue_redraw()
## Draws all three Path2D curves on top of the grid while the game is running.
@export var debug_draw_paths_at_runtime: bool = false:
	set(value):
		debug_draw_paths_at_runtime = value
		queue_redraw()

const DEBUG_LANE_COLORS: Array[Color] = [
	Color(0.25, 0.85, 1.0, 0.9),
	Color(0.35, 1.0, 0.45, 0.9),
	Color(1.0, 0.72, 0.25, 0.9),
]
const DEBUG_LANE_OFFSETS: Array[Vector2] = [
	Vector2(-3.0, -2.0),
	Vector2(0.0, 0.0),
	Vector2(3.0, 2.0),
]

@onready var defense_grid: DefenseGrid = $DefenseGrid
@onready var placement_overlay: PlacementOverlay = $PlacementOverlay
@onready var world_entities: Node2D = $WorldEntities
@onready var top_left_path: Path2D = $WorldEntities/Paths/TopLeftPath
@onready var top_path: Path2D = $WorldEntities/Paths/TopPath
@onready var top_right_path: Path2D = $WorldEntities/Paths/TopRightPath
@onready var trash_bin: TrashBin = $WorldEntities/TrashBin
@onready var defense_player: DefensePlayer = $PlatformEntities/DefensePlayer
@onready var left_upgrade_zone: UpgradeZone = $PlatformEntities/LeftUpgradeZone
@onready var right_upgrade_zone: UpgradeZone = $PlatformEntities/RightUpgradeZone
@onready var towers_container: Node2D = $PlatformEntities/Towers
@onready var projectiles_container: Node2D = $Projectiles
@onready var placement_controller: DefensePlacementController = $PlacementController
@onready var wave_manager: ZombieWaveManager = $ZombieWaveManager
@onready var wave_panel: PanelContainer = %WavePanel
@onready var wave_label: Label = %WaveLabel

var _entry_paths: Array[Path2D] = []
var _upgrade_zones: Array[UpgradeZone] = []
var _next_spawn_index: int = 0
var _next_evict_zone_index: int = 0


func _ready() -> void:
	_entry_paths = [top_left_path, top_path, top_right_path]
	_upgrade_zones = []
	for zone: UpgradeZone in [left_upgrade_zone, right_upgrade_zone]:
		if zone != null:
			_upgrade_zones.append(zone)

	if not defense_grid.grid_regenerated.is_connected(_sync_paths_from_grid):
		defense_grid.grid_regenerated.connect(_sync_paths_from_grid)

	_sync_paths_from_grid()

	if Engine.is_editor_hint():
		return

	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor()
	if placement_controller != null:
		placement_controller.setup(
			defense_grid,
			defense_player,
			placement_overlay,
			world_entities,
			towers_container,
			_upgrade_zones,
			scale_factor,
			trash_bin
		)
		placement_controller.projectile_fired.connect(_on_tower_projectile_fired)
		placement_controller.consumable_used.connect(_on_consumable_used)

	_register_preplaced_pickups()
	_spawn_zone_starting_upgrades()

	if not GameEvents.upgrades_delivered.is_connected(_on_upgrades_delivered):
		GameEvents.upgrades_delivered.connect(_on_upgrades_delivered)

	if wave_manager != null:
		GameEvents.set_defense_waves_completed(0)
		wave_manager.spawn_requested.connect(_on_wave_spawn_requested)
		wave_manager.wave_started.connect(_on_wave_started)
		wave_manager.wave_cleared.connect(_on_wave_cleared)
		wave_manager.wave_progress_changed.connect(_on_wave_progress_changed)
		wave_manager.inter_wave_countdown_updated.connect(_on_inter_wave_countdown_updated)
		if auto_spawn_enabled:
			wave_manager.start_waves()
		else:
			_set_wave_hud_visible(false)


func _draw() -> void:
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
		draw_polyline(shifted, color, 2.0, true)

		for pt_idx: int in range(path_node.curve.point_count):
			draw_circle(path_node.curve.get_point_position(pt_idx) + offset, 3.0, color)


## Delivers UpgradeItemData items from the puzzle side (instant consumables or staged pickups).
func deliver_upgrade_items(items: Array[UpgradeItemData]) -> int:
	if items.is_empty():
		return 0

	var blocked: Dictionary = placement_controller.placed_towers if placement_controller != null else {}
	var delivered_count: int = 0
	for item: UpgradeItemData in items:
		if item == null or not item.can_pickup:
			continue
		if item is UpgradeConsumableData:
			if _apply_consumable_upgrade(item as UpgradeConsumableData):
				delivered_count += 1
			continue

		var target_zone: UpgradeZone = _pick_zone_for_item(item, blocked)
		if target_zone != null and target_zone.spawn_item(item, blocked) != null:
			delivered_count += 1
	return delivered_count


## Spawns a zombie on the given entry lane (0 = top-left, 1 = top, 2 = top-right; -1 = cycle).
func spawn_zombie(entry_index: int = -1, max_health: int = -1) -> Zombie:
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

	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor()
	var zombie: Zombie = zombie_scene.instantiate() as Zombie
	zombie.scale = Vector2(scale_factor, scale_factor)
	zombie.reached_exit.connect(_on_zombie_reached_exit)
	zombie.died.connect(_on_zombie_died)
	target_path.add_child(zombie)
	if max_health > 0:
		zombie.set_max_health(max_health)
	if wave_manager != null:
		wave_manager.register_zombie(zombie)
	return zombie


func _apply_consumable_upgrade(upgrade: UpgradeConsumableData) -> bool:
	if upgrade == null:
		return false
	var applied: bool = false
	if upgrade.max_health_bonus > 0 or upgrade.heal_amount > 0:
		var exit_door: ExitDoor = defense_grid.get_exit_door() if defense_grid != null else null
		if exit_door != null and exit_door.apply_health_upgrade(upgrade):
			applied = true
	if upgrade.speed_boost_multiplier > 1.0:
		if defense_player != null and defense_player.apply_consumable_upgrade(upgrade):
			applied = true
	return applied


func _sync_paths_from_grid() -> void:
	for i: int in range(_entry_paths.size()):
		if i < defense_grid.get_entry_count():
			_entry_paths[i].curve = defense_grid.build_curve_for_entry(i)

	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor()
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

	if trash_bin != null:
		trash_bin.scale = Vector2(scale_factor, scale_factor)

	if defense_player != null:
		defense_player.scale = Vector2(scale_factor, scale_factor)
		var spawn_cell: Vector2i = defense_grid.get_default_player_spawn_cell()
		if Engine.is_editor_hint():
			defense_player.global_position = defense_grid.cell_to_world(spawn_cell)
		else:
			defense_player.configure_grid(defense_grid)
			defense_player.set_grid_cell(spawn_cell)
	queue_redraw()


func _pick_zone_for_item(item: UpgradeItemData, blocked: Dictionary) -> UpgradeZone:
	if _upgrade_zones.is_empty() or item == null:
		return null

	for zone: UpgradeZone in _upgrade_zones:
		if zone != null and zone.has_free_space_for(item, blocked):
			return zone

	var zone_count: int = _upgrade_zones.size()
	for offset: int in range(zone_count):
		var idx: int = (_next_evict_zone_index + offset) % zone_count
		var zone: UpgradeZone = _upgrade_zones[idx]
		if zone != null and zone.can_fit_item(item, blocked):
			_next_evict_zone_index = (idx + 1) % zone_count
			return zone
	return null


func _spawn_zone_starting_upgrades() -> void:
	var blocked: Dictionary = placement_controller.placed_towers if placement_controller != null else {}
	for zone: UpgradeZone in _upgrade_zones:
		if zone != null:
			zone.spawn_starting_upgrades(blocked)


func _register_preplaced_pickups() -> void:
	if defense_grid == null:
		return
	for zone: UpgradeZone in _upgrade_zones:
		if zone != null:
			zone.register_preplaced_pickups()


func _on_consumable_used(upgrade: UpgradeConsumableData) -> void:
	_apply_consumable_upgrade(upgrade)


func _on_wave_spawn_requested(entry_index: int, max_health: int) -> void:
	spawn_zombie(entry_index, max_health)


func _set_wave_hud_visible(is_visible: bool) -> void:
	if wave_panel != null:
		wave_panel.visible = is_visible
	if wave_label != null:
		wave_label.visible = is_visible


func _on_wave_started(wave_number: int, zombie_count: int, _zombie_max_health: int) -> void:
	if wave_label != null:
		_set_wave_hud_visible(true)
		wave_label.text = "WAVE %d  (%d)" % [wave_number, zombie_count]


func _on_wave_cleared(wave_number: int) -> void:
	GameEvents.set_defense_waves_completed(wave_number)


func _on_wave_progress_changed(wave_number: int, alive_count: int, remaining_to_spawn: int) -> void:
	if wave_label == null or wave_number <= 0:
		return
	var total_left: int = alive_count + remaining_to_spawn
	if total_left > 0:
		_set_wave_hud_visible(true)
		wave_label.text = "WAVE %d  (%d)" % [wave_number, total_left]


func _on_inter_wave_countdown_updated(next_wave_number: int, seconds_remaining: float) -> void:
	if wave_label == null:
		return
	var secs: int = maxi(1, int(ceil(seconds_remaining)))
	_set_wave_hud_visible(true)
	wave_label.text = "WAVE %d IN %ds" % [maxi(1, next_wave_number), secs]


func _on_zombie_died(_zombie: Zombie, source_name: String) -> void:
	if not Engine.is_editor_hint():
		RunStats.record_zombie_kill(source_name)


func _on_zombie_reached_exit(_zombie: Zombie) -> void:
	if not Engine.is_editor_hint():
		GameEvents.zombie_escaped.emit()


func _on_upgrades_delivered(items: Array[UpgradeItemData]) -> void:
	if not Engine.is_editor_hint():
		deliver_upgrade_items(items)


func _on_tower_projectile_fired(
	projectile_scene: PackedScene,
	attack_data: AttackData,
	muzzle_pos: Vector2,
	direction: Vector2
) -> void:
	if projectile_scene == null or projectiles_container == null:
		return

	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor()
	var projectile: Node2D = projectile_scene.instantiate() as Node2D
	if projectile == null:
		return
	projectile.scale = Vector2(scale_factor, scale_factor)
	projectiles_container.add_child(projectile)
	if projectile is TowerProjectile and attack_data is BulletAttackData:
		(projectile as TowerProjectile).setup(attack_data as BulletAttackData, direction, muzzle_pos)
	elif projectile is TowerZap and attack_data is ZapAttackData:
		(projectile as TowerZap).setup(attack_data as ZapAttackData, direction, muzzle_pos)
